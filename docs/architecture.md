# Architecture

## Overview

This project avoids relying on Codex Desktop `notify` and `hooks.json` for delivery because those paths proved unreliable in real Desktop usage.

Instead, it uses a local monitor that reads Codex session logs directly and sends phone notifications through Bark.

## Main pieces

### Bark sender

- Path: `outputs/bark-notify/Send-CodexBark.ps1`
- Responsibility: send one Bark push using local config or explicit parameters

### Task monitor

- Path: `outputs/codex-task-monitor/Run-CodexTaskMonitor.ps1`
- Responsibility: watch local session and desktop approval logs, read appended records and periodically rescan for missed events.
- `NotificationDelivery.ps1` filters completions, manages retries and renders messages using the saved preferences.
- `DesktopApprovalNotifications.ps1` tracks pending approvals in memory.

### Dashboard

- Paths:
  - `outputs/codex-task-monitor/Serve-CodexTaskMonitorDashboard.ps1`
  - `outputs/codex-task-monitor/dashboard.html`
- Responsibility: expose a small local status page and a test notification endpoint

## State model

The monitor persists these fields in local state.

- `lastSeenCompletedAt`
- `notifiedTurnIds`
- `startedAt`
- `pending` holds task references and retry information without storing reply text.

The monitor loads state on startup and reloads preferences and language when their files change. It skips existing completions on first launch. After a restart, it can pick up the most recent missed completion. Previously queued failures retry independently using the source logs.

## Tradeoffs

### Why watch session logs

Pros:

- Works even when Desktop hook plumbing is unreliable
- Easy to understand and debug
- No external service besides Bark

Cons:

- Desktop-internal event shape could change in future versions
- When filesystem events are missed, delivery can be delayed until the next scan
- Current implementation is Windows and PowerShell first

## Future cleanup

- Move scripts out of `outputs/` into a cleaner source layout
- Support more push providers behind one common interface
