# Codex iPhone Notifier

**简体中文** · [English](README.en.md)

在 Windows 上运行 Codex 时，你可以离开电脑，让 iPhone 上的 Bark 提醒你回来查看结果。每次主任务完成，通知会附上最终回复的第一段摘要和完成时间（中国时间，UTC+8）。遇到需要确认的电脑操作，手机也会收到提醒，审批在电脑上的 Codex 中完成。

本项目由 StraycatQ 基于 C0llap5ar 的原项目维护，沿用 MIT 许可证并保留原提交历史。[原项目](https://github.com/C0llap5ar/codex-iphone-notifier) · [更新记录](CHANGELOG.md)

## 快速开始

1. 在 iPhone 上打开 Bark，从「服务器」页复制自己的设备推送地址。
2. 在本仓库选择 **Code → Download ZIP**，解压到希望长期存放程序的目录。
3. 在解压后的项目目录打开 PowerShell，把示例地址替换成自己的 Bark 地址，运行一次配置命令。

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\Setup-CodexMonitor.ps1 -BarkUrl "https://api.day.app/your-device-key/"
   ```

4. 双击 `CodexMonitorGui.cmd` 打开程序，通知监控会随窗口启动。用界面中的测试通知确认 iPhone 可以收到推送。

如果使用带有 `CodexMonitorGui-ps2exe-win64.zip` 的发布版本，可解压该压缩包，运行 `CodexMonitorGui.exe`，在界面中填写 Bark 地址并保存。

## 日常使用

| 想做什么 | 怎么操作 |
| --- | --- |
| 后台接收提醒 | 最小化窗口。监控运行时，Windows 通知区域会显示单色手机图标，双击可回到主窗口。 |
| 暂停提醒 | 关闭程序窗口。下次打开程序即可恢复监控。 |
| 开机后自动提醒 | 在程序里开启登录自启，登录 Windows 后会直接进入托盘。 |
| 检查运行情况 | 在主窗口查看状态、最近日志和错误。需要更多信息时可单独打开网页面板。 |

程序读取本机 Codex 会话日志中的 `task_complete` 事件，只对主任务的完成记录发出提醒。重开程序时，如果已有监控记录且积累了多条未发通知，只补发最近一条。监控会复用未变化日志的解析结果，减少重复读取。电脑操作待确认提醒依赖 Codex Desktop 的日志格式。

![Codex Monitor 中文界面，显示通知监控状态、今日完成数和最近日志](docs/assets/gui-preview-zh-CN.png)

网页看板（示例数据）

![网页看板显示监控状态、今日完成任务和累计通知数。最近完成、快照更新和监控启动的时间与日期分行对齐。](docs/assets/dashboard-preview-zh-CN.png)

## 命令行使用

配置完成后，可运行健康检查，同时发送一条测试推送并启动本地面板。

```powershell
powershell -ExecutionPolicy Bypass -File .\Test-CodexMonitor.ps1 -SendNotification -StartDashboard
```

也可以从命令行启动监控和打开面板。

```powershell
powershell -ExecutionPolicy Bypass -File .\CodexMonitor.ps1 -Action start
powershell -ExecutionPolicy Bypass -File .\CodexMonitor.ps1 -Action open
```

## 项目文件

| 路径 | 用途 |
| --- | --- |
| `outputs/bark-notify/` | Bark 推送脚本和配置模板 |
| `outputs/codex-task-monitor/` | 后台监控、本地面板和运行状态 |
| `outputs/ntfy-notify/` | 早期使用的 ntfy 推送实现 |
| `locales/` | 桌面界面的中英文文本 |
| `docs/` | 架构说明、版本记录和界面截图 |

发布或分享自己的版本时，使用示例配置，将个人 Bark 地址、日志、PID 和状态文件留在本机。[架构说明](docs/architecture.md) · [贡献指南](CONTRIBUTING.md) · [MIT 许可证](LICENSE)
