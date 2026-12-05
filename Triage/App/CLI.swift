import Foundation

/// `triage` on the command line: the app's own binary started with a subcommand instead of as the
/// menu-bar app. It uses the app's GitHub login and reads the app's saved state (snoozes, saved threads,
/// threads moved back to the inbox), so `triage list` gives the same threads as the Inbox tab. It never
/// writes that state: the running app owns it.
enum CLI {
    private static let commands: Set<String> = ["list", "done", "read", "help", "--help", "-h", "version", "--version"]

    /// Started as `triage` (the installed link) it's always the command line, even with no or unknown
    /// arguments: a typo must not start a second copy of the app. The app's own binary needs a subcommand.
    static func wants(_ args: [String]) -> Bool {
        guard let first = args.first else { return false }
        let name = (first as NSString).lastPathComponent
        return name == "triage" || name == "triage-dev" || (args.count > 1 && commands.contains(args[1]))
    }

    static let usage = """
    Usage: triage <command> [options]

    Commands:
      list [inbox|unread|saved|snoozed|done]   The threads on that tab of the app (default: inbox)
          --filter, -f <query>   Filter like the app's search box, e.g. "repo:getgrav/grav is:issue is:open"
          --limit, -n <count>    At most this many threads, newest first
          --json                 One JSON array: id, repo, number, type, title, url, reason, unread,
                                 updated_at, state, author, labels, saved, snoozed_until, restored
      done <thread-id>...      Mark threads Done on GitHub, like the app's Done
      read <thread-id>...      Mark threads read on GitHub
      version                  Print Triage's version
      help                     Show this help

    Thread ids are the notification ids `list` prints. Filter keys: repo:, org:, reason:, is:, author:,
    label:, type: (comma means or, a leading - negates, e.g. -is:closed).
    """

    /// Started through a symlink (a `triage` on the PATH), Bundle.main can't find the app bundle, and so
    /// neither the bundle id that names the app's state file and Keychain item. Run again from the real path.
    static func reexecIfSymlinked() {
        var size: UInt32 = 0
        _NSGetExecutablePath(nil, &size)
        var path = [CChar](repeating: 0, count: Int(size))
        guard _NSGetExecutablePath(&path, &size) == 0, let real = realpath(path, nil) else { return }
        if strcmp(real, path) != 0 { execv(real, CommandLine.unsafeArgv) }
        free(real)
    }

    static func run(_ args: [String]) async -> Int32 {
        guard args.count > 1 else {
            print(usage)
            return 0
        }
        let rest = Array(args.dropFirst(2))
        switch args[1] {
        case "list": return await list(rest)
        case "done": return await mark(rest, done: true)
        case "read": return await mark(rest, done: false)
        case "version", "--version":
            print("Triage \(Bundle.main.shortVersion)")
            return 0
        case "help", "--help", "-h":
            print(usage)
            return 0
        default:
            printErr("triage: unknown command \(args[1]). Run `triage help` for the list.")
            return 2
        }
    }

    // MARK: list

    private static func list(_ args: [String]) async -> Int32 {
        var scope = InboxStore.Scope.inbox
        var filter = ""
        var json = false
        var limit: Int?
        var i = 0
        while i < args.count {
            let a = args[i]
            switch a {
            case "--json": json = true
            case "--filter", "-f", "--limit", "-n":
                guard i + 1 < args.count else { return fail("\(a) needs a value") }
                i += 1
                if a == "--filter" || a == "-f" {
                    filter = args[i]
                } else {
                    guard let n = Int(args[i]), n > 0 else { return fail("\(a) needs a positive number") }
                    limit = n
                }
            default:
                guard let s = InboxStore.Scope(rawValue: a) else { return fail("Unknown option or tab: \(a)") }
                scope = s
            }
            i += 1
        }
        guard let client = await client() else { return 1 }

        let local = LocalState.load()
        let now = Date()
        func isSnoozed(_ n: GHNotification) -> Bool {
            guard let s = local.snoozed[n.id] else { return false }
            return s.until > now && n.updatedAt <= s.updatedAt
        }

        var threads: [GHNotification]
        // Moved back to the inbox in the app, and not back in GitHub's inbox since (the app ends those).
        var restoredIDs: Set<String> = []
        do {
            guard case .updated(let inbox, _, _, _) = try await client.notifications(ifModifiedSince: nil) else { return 1 }
            let inboxIDs = Set(inbox.map(\.id))
            if scope == .done {
                guard case .updated(let done, _, _, _) = try await client.notifications(done: true, ifModifiedSince: nil, maxPages: 4) else { return 1 }
                threads = done.filter { !inboxIDs.contains($0.id) && !local.restored.contains($0.id) }
            } else {
                // Same as the app: threads moved back to the inbox there, and threads marked unread there.
                restoredIDs = local.restored.subtracting(inboxIDs)
                let restored = restoredIDs.compactMap { local.restoredThreads[$0] }
                threads = (inbox + restored).map { n in
                    var n = n
                    if local.markedUnread.contains(n.id) { n.unread = true }
                    return n
                }
                threads = threads.filter { n in
                    switch scope {
                    case .unread: n.unread && !isSnoozed(n)
                    case .saved: local.saved.contains(n.id)
                    case .snoozed: isSnoozed(n)
                    default: !isSnoozed(n)
                    }
                }
            }
        } catch {
            return fail(error.localizedDescription)
        }
        threads.sort { $0.updatedAt > $1.updatedAt }

        let info = await enrich(threads, client: client)
        let query = InboxQuery(filter)
        if !query.isEmpty {
            threads = threads.filter { n in
                let i = info[n.id]
                return query.matches(InboxQuery.Facts(
                    title: n.subject.title, repo: n.repository.fullName, owner: n.owner, reason: n.reason, kind: n.kind,
                    unread: n.unread, state: i?.state, author: i?.author?.login, authorIsBot: i?.author?.isBot ?? false,
                    labels: i?.labels.map(\.name) ?? [], saved: local.saved.contains(n.id), snoozed: isSnoozed(n)))
            }
        }
        if let limit { threads = Array(threads.prefix(limit)) }

        let items = threads.map { n in
            let i = info[n.id]
            var url = URLComponents(url: n.webURL, resolvingAgainstBaseURL: false)
            url?.query = nil
            url?.fragment = nil
            return Item(id: n.id, repo: n.repository.fullName, number: n.number, type: n.subject.type, title: n.subject.title,
                        url: i?.htmlURL ?? url?.string ?? n.repository.htmlUrl, reason: n.reason, unread: n.unread,
                        updatedAt: n.updatedAt, state: i.flatMap { stateName($0.state) }, author: i?.author?.login,
                        labels: i?.labels.map(\.name) ?? [], saved: local.saved.contains(n.id),
                        snoozedUntil: isSnoozed(n) ? local.snoozed[n.id]?.until : nil, restored: restoredIDs.contains(n.id))
        }

        if json {
            let enc = JSONEncoder()
            enc.keyEncodingStrategy = .convertToSnakeCase
            enc.dateEncodingStrategy = .iso8601
            enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            guard let data = try? enc.encode(items) else { return fail("Couldn't encode the list") }
            print(String(decoding: data, as: UTF8.self))
            return 0
        }
        if items.isEmpty {
            printErr("No threads on \(scope.label)\(query.isEmpty ? "" : " match the filter").")
            return 0
        }
        let refs = items.map { item in item.number.map { "\(item.repo)#\($0)" } ?? item.repo }
        let idWidth = items.map(\.id.count).max() ?? 0
        let refWidth = refs.map(\.count).max() ?? 0
        let stateWidth = items.map { ($0.state ?? "").count }.max() ?? 0
        for (item, ref) in zip(items, refs) {
            let state = item.state ?? ""
            let line = [pad(item.id, idWidth), pad(ref, refWidth), pad(state, stateWidth), (item.unread ? "• " : "  ") + item.title]
            print(line.joined(separator: "  "))
        }
        return 0
    }

    private struct Item: Encodable {
        var id: String
        var repo: String
        var number: Int?
        var type: String
        var title: String
        var url: String
        var reason: String
        var unread: Bool
        var updatedAt: Date
        var state: String?
        var author: String?
        var labels: [String]
        var saved: Bool
        var snoozedUntil: Date?
        var restored: Bool
    }

    private static func stateName(_ s: SubjectState) -> String? {
        s == .unknown ? nil : s.label.lowercased().replacingOccurrences(of: " ", with: "_")
    }

    /// State, author and labels for the issues, PRs and discussions, one GraphQL request per 40, as the app does.
    private static func enrich(_ threads: [GHNotification], client: GitHubClient) async -> [String: SubjectInfo] {
        let todo = threads.filter { $0.number != nil && ($0.kind == .issue || $0.kind == .pullRequest || $0.kind == .discussion) }
        var info: [String: SubjectInfo] = [:]
        for chunk in stride(from: 0, to: todo.count, by: 40).map({ Array(todo[$0..<min($0 + 40, todo.count)]) }) {
            let items = chunk.enumerated().map { i, n in
                (alias: "t\(i)", owner: n.owner, name: n.repoName, number: n.number!, discussion: n.kind == .discussion)
            }
            guard let data = try? await client.graphQL(Queries.batch(items), as: [String: AliasRepo?].self, allowPartial: true) else {
                printErr("Couldn't fetch state, author and labels; filters on them won't match.")
                continue
            }
            for (i, n) in chunk.enumerated() {
                if let repo = data["t\(i)"] ?? nil, let s = repo.issueOrPullRequest ?? repo.discussion { info[n.id] = SubjectInfo(s) }
            }
        }
        return info
    }

    // MARK: done / read

    private static func mark(_ ids: [String], done: Bool) async -> Int32 {
        guard !ids.isEmpty else { return fail("Give one or more thread ids (from `triage list`).") }
        if let bad = ids.first(where: { $0.isEmpty || !$0.allSatisfy(\.isASCII) || !$0.allSatisfy(\.isNumber) }) {
            return fail("Not a thread id: \(bad)")
        }
        guard let client = await client() else { return 1 }
        let restored = LocalState.load().restored
        var failed = false
        for id in ids {
            do {
                if done { try await client.markDone(thread: id) } else { try await client.markRead(thread: id) }
                print("\(done ? "Done" : "Read"): \(id)")
                if done, restored.contains(id) {
                    printErr("  \(id) was moved back to the inbox in the app, so it stays there until it's marked Done in the app.")
                }
            } catch {
                printErr("\(id): \(error.localizedDescription)")
                failed = true
            }
        }
        return failed ? 1 : 0
    }

    // MARK: Helpers

    private static func client() async -> GitHubClient? {
        guard let token = await TokenProvider.resolve()?.token else {
            printErr("Not signed in: add a token in Triage's Settings, or sign in with `gh auth login`.")
            return nil
        }
        return GitHubClient(token: token)
    }

    private static func pad(_ s: String, _ width: Int) -> String { s.padding(toLength: max(width, s.count), withPad: " ", startingAt: 0) }

    private static func printErr(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

    private static func fail(_ message: String) -> Int32 {
        printErr("triage: \(message)")
        return 1
    }
}
