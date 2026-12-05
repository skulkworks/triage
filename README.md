# Triage

A menu-bar inbox for GitHub notifications on macOS 26+. It does what the github.com inbox does (read, done, save, unsubscribe, filters) and lets you read the whole conversation and act on it without opening a browser: reply, close or reopen with a reason, merge, approve, label, assign yourself, react.

![Triage with a pull request open, in the made-up demo inbox](docs/screenshot.png)

## Install

Triage needs macOS 26 (Tahoe) or later.

```sh
brew install --cask skulkworks/tap/triage
```

Or download the DMG from [Releases](https://github.com/skulkworks/triage/releases). Triage updates itself with Sparkle; turn automatic checks on or off in Settings › General.

Sign in with the GitHub CLI (`gh auth login`), or paste a personal access token with the **notifications** and **repo** scopes.

## Using it

- Click the tray icon in the menu bar, or press ⌃⌥G from any app. Right-click the icon for Refresh, Open in Window, Settings and Quit.
- If a menu-bar manager (Hidden Bar, Bartender, Ice) hides the icon, the inbox opens as a window instead.
- Sign-in uses the GitHub CLI's login (`gh auth login`) automatically, or a personal access token saved in the Keychain (classic tokens need the `notifications` and `repo` scopes).

Keyboard: j/k move, ↩ open, e or ⌫ done (in the Done tab, move back to the inbox), ⇧I read, ⇧U unread (in the app only, see below), s save, z snooze until tomorrow, ⇧M unsubscribe, o open on github.com, r reply, ⌘↩ send, ⇧⌘↩ close with comment, ⌘Z undo, ⌘F filter, ⌘R refresh, esc close, ? shortcuts.

## Beyond the web inbox

- **Undo**: done and unsubscribe wait a few seconds (configurable) before they're sent, so ⌘Z works.
- **Done tab**: your most recent 200 done threads, for finding one you cleared too early. Open, read and reply as usual, or move it back to the inbox (see below).
- **Tidy menu** (wand icon): mark whole groups done at once: closed and merged threads, everything read, releases, bot activity, CI.
- **Snooze**: hide a thread until later. New activity on it brings it back early.
- **Saved filters** using GitHub-style queries: `repo:getgrav/grav reason:mention,assign is:open -is:release crash`.
- **"New since you last read"** divider in the conversation, and it scrolls there.
- **Snippets** (saved replies) in the reply box, quote-reply and @mention from any comment.
- Links to issues or PRs that are also in the inbox open in the app.
- macOS notifications for new activity (choose which reasons), with Done and Mark as read on the banner.

GitHub's API can't mark a thread unread or move a done thread back to the inbox, so both work inside the app only. A thread marked unread shows as unread here (and counts in the badge) until you open or read it, but github.com still shows it as read. A thread moved to the inbox stays in the app's inbox until you mark it done again, but github.com still shows it as done. New activity on the thread puts it back in GitHub's inbox anyway.

## Command line

The app's binary doubles as a `triage` command, so scripts and coding agents can get the same list the Inbox tab shows: GitHub's not-done threads, less the ones snoozed in the app, plus the ones moved back to the inbox there. It uses the app's sign-in and reads its saved state, and it never changes that state.

Install it from Settings › General › Command line, which links it into a bin folder on your PATH that you can write to (`~/.local/bin`, `~/bin`, `/opt/homebrew/bin` or `/usr/local/bin`). Without installing, run it by its full path: `/Applications/Triage.app/Contents/MacOS/Triage list`.

```sh
triage list                                  # the Inbox tab: id, repo#number, state, title (• marks unread)
triage list unread                           # or saved, snoozed, done
triage list -f "repo:getgrav/grav is:issue is:open" --json
triage done 27856793019 27854167263          # mark Done on GitHub
triage read 27856793019                      # mark read on GitHub
```

`--json` prints one array with `id`, `repo`, `number`, `type`, `title`, `url`, `reason`, `unread`, `updated_at`, `state` (`open`, `closed`, `merged`, `draft`, `not_planned`, `duplicate`, `answered`), `author`, `labels`, `saved`, `snoozed_until` and `restored` (moved back to the inbox in the app). `-f` takes the same queries as the filter box, and `-n` limits the count. Run `triage help` for the rest.

## Building

```sh
xcodegen generate
xcodebuild -project Triage.xcodeproj -scheme Triage -configuration Debug -derivedDataPath build/DerivedData build
```

Debug builds are "Triage Dev" (`dev.skulkworks.triage.debug`) with their own Keychain item and settings. `-triageSelfTest -triageOut <dir>` runs read-only checks against the signed-in account and writes rendered conversations to `<dir>`. `-triageDemo` fills the app with a made-up inbox (`Triage/Store/DemoData.swift`) without signing in or touching GitHub or the saved state; with `-triageWindow`, `-triageShowOnLaunch`, `-triageOpenThread <id>` (the demo's ids are `demo-1` to `demo-11`, done ones `demo-21` to `demo-25`), `-triageScope <tab>`, `-triageSearch <query>` and `-triageAppearance light|dark` it's how the README and website screenshots are made.

Releases go through `scripts/release.sh`, which drives SkulkWorks' shared release scripts (a private repo): archive with Developer ID, notarize, DMG, Sparkle appcast on `updates.skulkworks.dev/triage`, the Homebrew cask, and a GitHub Release. Release notes live in `changelog/<version>.md`. Building the app needs none of that.

## License

Apache License 2.0. See [LICENSE](LICENSE).
