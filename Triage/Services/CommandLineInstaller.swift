import Foundation

/// Links the app's binary into a bin folder as `triage` (Settings › General › Command line), the way
/// other Mac apps install their command-line tool. Only folders the user can write to, so no password.
enum CommandLineInstaller {
    enum Status: Equatable {
        case notInstalled
        /// A link to this copy of the app.
        case installed(link: String)
        /// A link to another copy (an older download, a moved app), or to one that's gone.
        case otherCopy(link: String)
    }

    struct Folder: Hashable, Identifiable {
        var path: String
        var onPath: Bool
        var id: String { path }
        var display: String { path.replacingOccurrences(of: NSHomeDirectory(), with: "~", options: .anchored) }
    }

    /// Debug builds link as `triage-dev`, so they never replace the real one.
    static var name: String { Bundle.main.bundleIdentifier?.hasSuffix(".debug") == true ? "triage-dev" : "triage" }

    static var executable: String? { Bundle.main.executableURL?.resolvingSymlinksInPath().path }

    /// Run from the DMG or a quarantined download, the app's path is temporary, and a link to it would break.
    static var runningFromTemporaryPath: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/")
    }

    /// The bin folders worth offering, in order of preference. Tool-specific folders on the PATH
    /// (~/.cargo/bin, ~/.bun/bin…) aren't offered even when writable.
    private static let preferred = [NSHomeDirectory() + "/.local/bin", NSHomeDirectory() + "/bin", "/opt/homebrew/bin", "/usr/local/bin"]

    /// The login shell's PATH. An app opened from Finder only gets launchd's short PATH, and most people
    /// set theirs in .zshrc, so this asks an interactive login shell. `printenv` gives it colon-separated in
    /// every shell (fish's own $PATH is a list joined with spaces).
    static func shellPath() async -> [String] {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let found: String? = await withCheckedContinuation { cont in
            ShellPathReader(shell: shell) { cont.resume(returning: $0) }.start()
        }
        let path = found ?? ProcessInfo.processInfo.environment["PATH"] ?? ""
        return path.split(separator: ":").map(String.init)
    }

    /// Folders the link can go in: the preferred ones that are on the PATH and writable (or, in the home
    /// folder, can be made). If none is on the PATH, ~/.local/bin is offered anyway, marked as off the PATH.
    static func folders(path: [String]) -> [Folder] {
        let fm = FileManager.default
        let onPath = Set(path.map { ($0 as NSString).standardizingPath })
        let usable = preferred.filter { dir in
            guard onPath.contains(dir) else { return false }
            if fm.fileExists(atPath: dir) { return fm.isWritableFile(atPath: dir) }
            return dir.hasPrefix(NSHomeDirectory() + "/")
        }
        if usable.isEmpty { return [Folder(path: preferred[0], onPath: false)] }
        return usable.map { Folder(path: $0, onPath: true) }
    }

    /// Looks for an existing link in the PATH and the offered folders.
    static func status(path: [String]) -> Status {
        let dirs = NSOrderedSet(array: path.map { ($0 as NSString).standardizingPath } + preferred).array as! [String]
        for dir in dirs {
            let link = dir + "/" + name
            guard let target = triageTarget(link) else { continue }
            return target == executable ? .installed(link: link) : .otherCopy(link: link)
        }
        return .notInstalled
    }

    /// Where a `triage` link points, if it's a link to a copy of Triage (even one that's gone); nil for anything else.
    private static func triageTarget(_ link: String) -> String? {
        guard let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: link),
              dest.hasSuffix("/Triage.app/Contents/MacOS/Triage") || dest.hasSuffix("/Triage Dev.app/Contents/MacOS/Triage Dev")
        else { return nil }
        return URL(fileURLWithPath: link).resolvingSymlinksInPath().path
    }

    enum InstallError: LocalizedError {
        case temporaryPath, noExecutable, occupied(String)
        var errorDescription: String? {
            switch self {
            case .temporaryPath: "Move Triage to your Applications folder first: the command would stop working when this copy goes away."
            case .noExecutable: "Couldn't find Triage's own program to link to."
            case .occupied(let path): "\(path) already exists and isn't Triage's, so it was left alone."
            }
        }
    }

    /// Links `<folder>/triage` to this copy, replacing a link to another copy of Triage.
    static func install(in folder: String) throws -> String {
        guard !runningFromTemporaryPath else { throw InstallError.temporaryPath }
        guard let executable else { throw InstallError.noExecutable }
        let fm = FileManager.default
        let link = folder + "/" + name
        try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        if (try? fm.attributesOfItem(atPath: link)) != nil || (try? fm.destinationOfSymbolicLink(atPath: link)) != nil {
            guard triageTarget(link) != nil else { throw InstallError.occupied(link) }
            try fm.removeItem(atPath: link)
        }
        try fm.createSymbolicLink(atPath: link, withDestinationPath: executable)
        return link
    }

    /// Removes a link made by `install` (or Homebrew's, which `brew uninstall` would also remove).
    static func uninstall(_ link: String) throws {
        guard triageTarget(link) != nil else { throw InstallError.occupied(link) }
        try FileManager.default.removeItem(atPath: link)
    }
}

/// Runs the shell for `shellPath` and reports the PATH once, as soon as it's printed. Output is read as it
/// arrives: a shell config can start background helpers (ssh-agent, gpg-agent) that keep the pipe open
/// after the shell exits, so waiting for the end of the output could wait forever. An interactive shell
/// ignores SIGTERM, so a shell that stalls (a config waiting for input) gets SIGKILL after five seconds.
private nonisolated final class ShellPathReader: @unchecked Sendable {
    private let lock = NSLock()
    private let process = Process()
    private let pipe = Pipe()
    private var buffer = Data()
    private var finished = false
    private let done: (String?) -> Void

    init(shell: String, done: @escaping (String?) -> Void) {
        self.done = done
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-ilc", "printf '\\n__TRIAGE_PATH__'; /usr/bin/printenv PATH; printf '__END__\\n'"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
    }

    func start() {
        pipe.fileHandleForReading.readabilityHandler = { [self] handle in
            let data = handle.availableData
            if data.isEmpty { return finish(nil) }  // end of output without the PATH
            lock.lock()
            buffer.append(data)
            let text = String(decoding: buffer, as: UTF8.self)
            lock.unlock()
            if let start = text.range(of: "__TRIAGE_PATH__"),
               let end = text.range(of: "__END__", range: start.upperBound..<text.endIndex) {
                finish(text[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        // The last output can arrive just after the shell exits, so give it a moment.
        process.terminationHandler = { [self] _ in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { self.finish(nil) }
        }
        do {
            try process.run()
        } catch {
            return finish(nil)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { self.finish(nil) }
    }

    private func finish(_ path: String?) {
        lock.lock()
        guard !finished else { return lock.unlock() }
        finished = true
        lock.unlock()
        pipe.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        done(path.flatMap { $0.isEmpty ? nil : $0 })
    }
}
