# Changelog

## 1.0.1 (2026-11-30, build 4)

### Fixed
- The dropdown's arrow drifted off the menu-bar icon when the count changed while it was open (reading the last unread thread, for example); it now always points at the icon, and the count updates when the dropdown closes

## 1.0.0 (2026-11-27, build 3)

### New
- About Triage, from the menu-bar icon's right-click menu, the app menu and the inbox's ⋯ menu: the version, Check for Updates and links to the site, release notes, source and privacy policy

### Fixed
- The Settings window hid its tabs behind the toolbar's » button, so only General showed; Settings now has a standard tab bar

## 0.1.1 (2026-11-27, build 2)

### Improved
- Threads you've already opened now pick up changes made elsewhere (a comment from the browser or the CLI, a label, a close) without a manual refresh: Triage checks them against GitHub when you open one, on every poll and when the window comes forward

### Fixed
- Clicking a row that was still selected after closing its thread did nothing

## 0.1.0 (2026-11-22, build 1)

### New
- First release: your GitHub notifications inbox in the menu bar, with the whole conversation, replies and triage actions without opening a browser
- Done, Save, Snooze, Unsubscribe and Mark as read or unread, with undo, keyboard shortcuts and bulk actions
- Done tab for finding threads you cleared too early, with Move to Inbox
- Filters by repo, org, reason, state, label and author, plus saved filters
- Conversations are fetched ahead of time, so threads open instantly
- macOS notifications for new activity, a global hotkey and launch at login
