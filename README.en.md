# Codex iPhone Notifier

[简体中文](README.md) · **English**

Get an iPhone notification through Bark when Codex finishes a conversation turn on Windows. You can also receive a reminder when a computer action needs approval. Review and approve the action in Codex on your computer.

This fork is maintained by [byowenwen](https://github.com/byowenwen) and builds on [C0llap5ar/codex-iphone-notifier](https://github.com/C0llap5ar/codex-iphone-notifier). The original MIT license and Git history are retained.

## Download for Windows

1. Download the Windows x64 portable ZIP and extract the entire archive to a writable folder. [Download ZIP](https://github.com/byowenwen/codex-iphone-notifier/releases/latest/download/Codex-iPhone-Notifier-Windows-x64.zip) · [Release notes](https://github.com/byowenwen/codex-iphone-notifier/releases/latest)
2. Run `CodexMonitorGui.exe`. Choose English or Simplified Chinese in the language menu, paste your device URL from the Servers tab in Bark on your iPhone and select **Save and start monitoring**. The app skips this step if a valid URL is already configured.
3. Open the overview and select **Send Test Notification**. To repeat the four steps or change your device URL, select **Preferences → Notifications → Setup guide**.

![First launch with a language menu and four steps for connecting Bark on your iPhone](docs/assets/gui-setup-en-US.png)

## Daily use

The monitor reads `task_complete` events from local Codex session logs. Progress updates and subagent completions do not trigger completion alerts. Approval reminders depend on the Codex Desktop log format. The desktop and web logs show the latest events first. You can copy the full task ID from the dashboard.

![Codex Monitor GUI](docs/assets/gui-preview-clean.png)

### Preferences

The Bark URL is masked by default. Use the eye icon to reveal it temporarily. Select **Setup guide** in the Notifications section to revisit the four steps with your current Bark URL. Cancel to keep your settings or save a new URL and send a test notification from Overview.

![Preferences with window behavior, tray mode, language, setup guide and web dashboard controls](docs/assets/gui-settings-en-US.png)

### Notification preferences

Open **Notifications** to preview a sample message. Select **Save preferences** to apply changes without restarting the monitor.

- **Delivery** — Toggle completion and approval alerts independently and choose a sound. The first launch skips historical tasks. On later starts you can send only the latest missed alert or skip missed alerts entirely.
- **Quiet hours** — Set a local time range that can span midnight. Skipped alerts are never replayed. Manual tests still work.
- **Message content** — Bark receives the fields you enable. The project name uses only the last folder name. Duration appears when available, and completion time uses UTC+8. The summary uses the first paragraph of the final reply, limited to 80, 160, 320 or 500 characters. For sensitive work, disable project names and reply summaries.
- **Delivery failures** — Each failed completion alert gets up to six independent retries with increasing delays.

![Delivery options, quiet hours, message fields and a sample notification](docs/assets/gui-notifications-en-US.png)

### Closing the window

The GUI starts the monitor when opened. In **Preferences → Window and tray**, choose whether minimizing hides the window in the tray (default), shows a compact status window, or minimizes to the taskbar. Click × to choose **Minimize** or **Exit and stop services**. Minimize uses your preferred window mode. Select **Remember my choice** to reuse that action, or restore **Ask every time** under **When closed**. Double-click the tray icon to restore the window, or use **Exit** in its menu to stop monitoring. To use only the desktop monitor and phone notifications, clear **Enable local web dashboard** in Preferences. This stops the local web service. Re-enable it to open the dashboard on demand. Startup can launch directly into the tray.

![Choose whether to minimize or stop services and exit, with an option to remember the choice](docs/assets/gui-close-en-US.png)

### Local dashboard (sample data)

- **Tasks completed today** counts each main conversation turn once on the day it finishes, using your computer’s local time. This includes older conversations.
- **Notifications sent** counts completion alerts, approval reminders, and tests accepted by Bark. A successful test increments only this total.

![Dashboard showing monitor status, task and notification totals, and aligned times and dates for the last completion, snapshot, and monitor start](docs/assets/dashboard-preview.png)

## Quick start from source

Run `CodexMonitorGuiLauncher.vbs` and follow the same setup prompt. For command-line use, follow the steps below.

1. Install Bark on iPhone and copy your device URL.
2. Run:

```powershell
powershell -ExecutionPolicy Bypass -File .\Setup-CodexMonitor.ps1 -BarkUrl "https://api.day.app/your-device-key/"
```

3. Run a local health check:

```powershell
powershell -ExecutionPolicy Bypass -File .\Test-CodexMonitor.ps1 -SendNotification -StartDashboard
```

4. Start the monitor:

```powershell
powershell -ExecutionPolicy Bypass -File .\CodexMonitor.ps1 -Action start
```

5. Open the dashboard:

```powershell
powershell -ExecutionPolicy Bypass -File .\CodexMonitor.ps1 -Action open
```

## Desktop GUI

Use the desktop controls to manage the following options.

- The monitor and web dashboard buttons each switch between enabling and turning off their own service. **Open web dashboard** opens it in your browser.
- **Stop services** stops both services and keeps the window open. **Restart services** restarts the services that were running.
- Bark URL and dashboard port settings
- Recent log view
- Error and diagnostic summaries
- Startup toggle
- Tray behavior
- Local cleanup and rebuild action

## Project layout

- `outputs/bark-notify`: Bark sender script and Bark config
- `outputs/codex-task-monitor`: background monitor, dashboard, and monitor state files
- `outputs/ntfy-notify`: older `ntfy` path kept as reference
- `locales/`: GUI language files
- `docs/`: architecture notes, release notes, and preview assets

## Useful scripts

- `Setup-CodexMonitor.ps1`: generate local config files
- `Test-CodexMonitor.ps1`: run a local health check
- `Install-CodexMonitorStartup.ps1`: install Windows logon startup
- `Uninstall-CodexMonitorStartup.ps1`: remove Windows logon startup
- `Restore-CodexMonitorWindow.ps1`: pull the GUI window back to the foreground if needed

## Notes

- This is currently optimized for Windows-first practical use.
- Bark is the default iPhone path because it proved more reliable than `ntfy` on this setup.
- The runtime layout still uses `outputs/` to avoid breaking a known-good working local setup during the first public release.
- Release packages should contain only template config and no local Bark URL, PID, log, or state files.

Architecture notes live in [docs/architecture.md](docs/architecture.md).

## License

MIT
