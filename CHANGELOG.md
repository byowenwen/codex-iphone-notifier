# Changelog

All notable changes to this project will be documented in this file.

## [0.3.0] - 2026-12-28

### Added

- Watch changed session and approval logs, read appended records and rescan periodically to catch missed filesystem events.
- Configure completion and approval alerts, sound, summary length, startup replay and local quiet hours in Notifications. Manual tests bypass quiet hours.
- Preview project name, elapsed time, China time and the first paragraph of the final reply. The monitor uses only the last folder name as the project label. Selected fields are sent to Bark.

### Changed

- Show the newest events first in the desktop and web logs, with separate columns for time, event, details and status. Keep the current scroll position when reviewing earlier entries.
- Align the overview cards and let users copy the full task ID from the web dashboard.

### Fixed

These fixes were tested as part of the 0.2.3 work and ship directly in 0.3.0.

- Skip historical events on first launch. Track failed completions separately and retry with increasing delays, up to six retries. A later success no longer drops a failed notification.
- Hide the Bark URL in Preferences and setup until revealed. The local configuration format is unchanged for existing links.
- Warn in the monitor log when desktop approval logs are unavailable or a review line is unrecognized.

## [0.2.2] - 2026-12-23

### Added

- Choose English or Simplified Chinese on first launch and follow four steps to connect Bark. The monitor starts after you save a device URL.
- Reopen the guide from Preferences → Notifications → Setup guide. Cancel to keep your current settings.
- Show an example in an empty Bark field and flag incomplete URLs before saving.

### Changed

- Updated the preferences menus and the close dialog. Both READMEs now show the setup guide, overview, preferences, close dialog and local dashboard.

### Fixed

- Made the corners of both desktop tabs clickable and reduced pauses during menu interaction and automatic refresh.

## [0.2.1] - 2026-12-23

### Fixed

- Count each main conversation turn once on its local completion date, including turns in older sessions. Reuse file offsets across refreshes.
- Persist the number of notifications accepted by Bark independently of the 200-entry deduplication list. Include successful tests and approval reminders.
- Recover past completion and approval sends from available monitor logs on first use. Earlier versions did not log test sends.
- Refresh the web dashboard snapshot when it is requested and explain both counters on hover.

## [0.2.0] - 2026-11-30

### Changed

- Read bounded session tails and reuse parsed events for unchanged files to reduce polling work.
- Parse structured completion records and exclude subagent completions and approval-review output.
- Coalesce missed notifications at startup into the latest completion while retaining failed sends for retry.
- Include the final reply's first paragraph and completion time in China time (UTC+8).
- Start monitoring when the GUI opens, minimize to tray, stop on close, and support tray startup.
- Treat a running notification monitor with an unopened dashboard as healthy.
- Skip full dashboard refresh while the GUI is hidden.
- Use transparent monochrome tray icons that follow the Windows taskbar theme.

### Added

- Windows x64 portable ZIP with a double-click launcher and first-run preferences.
- Independent service toggles, compact window and tray modes, remembered close choices, and an optional local web dashboard.
- Bilingual desktop and dashboard previews in the Chinese and English READMEs.
- Desktop computer-use approval reminders based on local Codex Desktop logs. This integration depends on the desktop log format and sends reminders only.

## [0.1.0] - 2026-06-23

### Added

- Bark-based iPhone notification path for Codex task completion
- Local Windows monitor that watches `~/.codex/sessions` for `task_complete` events
- Local dashboard with monitor status, recent log view, today count, and test notification button
- `Setup-CodexMonitor.ps1` bootstrap script for generating local configs
- `Test-CodexMonitor.ps1` health check script
- Windows logon startup installer and uninstaller
- Example config files for Bark and the monitor
- Root repository docs, MIT license, and git ignore rules for local secrets and runtime files

### Changed

- Monitor now reloads persisted state during polling so manual recovery edits take effect without restart
- Monitor now logs Bark send failures without crashing the background process
- Bark sender now supports optional subtitle and body fields

### Notes

- The folder layout still uses `outputs/` to avoid breaking a working local setup during the first public release
- A future release may move runtime and source files into a cleaner top-level `src/` or `tools/` structure
