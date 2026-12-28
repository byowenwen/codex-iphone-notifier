# Codex iPhone Notifier

**简体中文** · [English](README.en.md)

在 Windows 上运行 Codex 时，主对话每完成一轮，iPhone 上的 Bark 就能收到提醒。你可以选择是否附带项目名、耗时、完成时间和回复摘要。遇到需要确认的电脑操作，也可以让手机提醒你回到电脑上审批。

本项目由 [byowenwen](https://github.com/byowenwen) 基于 C0llap5ar 的原项目维护，沿用 MIT 许可证并保留原提交历史。[原项目](https://github.com/C0llap5ar/codex-iphone-notifier) · [更新记录](CHANGELOG.md)

## 下载 Windows 版

1. 下载 Windows x64 便携包并完整解压到可写目录。[下载 ZIP](https://github.com/byowenwen/codex-iphone-notifier/releases/latest/download/Codex-iPhone-Notifier-Windows-x64.zip) · [发行说明](https://github.com/byowenwen/codex-iphone-notifier/releases/latest)
2. 双击 `CodexMonitorGui.exe`。首次打开时，先选择简体中文或 English，再粘贴从 iPhone 上 Bark「服务器」页复制的设备链接，点击「保存并开始监控」。已有有效链接时会跳过这一步。
3. 在「运行概览」点击「发送测试通知」。以后可在「偏好设置 → 通知」点击「引导模式」，重新查看四步引导或更换链接。

![首次启动时选择语言，按四步引导安装 Bark、允许通知并填写设备链接](docs/assets/gui-setup-zh-CN.png)

## 从源码运行

1. 在 iPhone 上打开 Bark，从「服务器」页复制自己的设备推送地址。
2. 在本仓库选择 **Code → Download ZIP**，解压到希望长期存放程序的目录。
3. 双击 `CodexMonitorGuiLauncher.vbs`，在首次配置窗口粘贴链接，点击「保存并开始监控」。用「发送测试通知」确认 iPhone 可以收到推送。

## 日常使用

| 想做什么 | 怎么操作 |
| --- | --- |
| 手动打开程序 | 默认显示主窗口。勾选「偏好设置 → 窗口与托盘 → 打开软件时不显示菜单」即可从托盘启动。程序已在运行时，再次双击快捷方式可唤回窗口。 |
| 单独启停服务 | 两个按钮按各自的运行状态在「启用」和「关闭」之间切换。关闭网页面板后仍可接收手机提醒；关闭监视器后仍可查看已运行的网页面板。 |
| 停止服务并保留窗口 | 点击「停止服务」可停止监视器和网页面板。窗口会保留，随时可以单独重新启用。 |
| 最小化窗口 | 在「偏好设置 → 窗口与托盘」可选择隐藏到右下角托盘（默认）、显示状态小窗或最小化到任务栏。双击托盘图标或点击小窗的「展开窗口」可回到主界面。 |
| 关闭窗口 | 点 × 可选「最小化」或「退出并停止服务」。勾选「记住我的选择，下次不再询问」可保存本次选择。在「偏好设置 → 窗口与托盘 → 点击关闭时」选「每次询问」可恢复提示。 |
| 开机后自动提醒 | 在偏好设置中勾选「开机自启」，登录 Windows 后会直接进入托盘。 |
| 禁用网页看板 | 在「偏好设置 → 通知」取消勾选「启用本地网页看板」。正在运行的网页服务会停止，桌面监控和手机提醒继续工作。重新勾选后可按需打开看板。 |
| 检查运行情况 | 在主窗口查看状态、最近日志和错误。需要更多信息时可单独打开网页面板。 |

监视器读取本机 Codex 会话日志中的 `task_complete` 事件。中途进度消息和子任务不会触发完成提醒。待确认提醒依赖 Codex Desktop 的日志格式。桌面和网页看板都把最新日志排在最上方，网页看板还可以复制完整任务 ID。

![Codex Monitor 中文界面，显示通知监控状态、今日完成数和最近日志](docs/assets/gui-preview-zh-CN.png)

### 偏好设置

Bark 链接默认遮挡，点击眼睛图标可临时查看。「通知」右上角的「引导模式」会带入当前的 Bark 链接。点击「取消」可保留原设置。保存新链接后，可回到「运行概览」发送测试通知。

![偏好设置中的窗口行为、托盘模式、语言、引导模式和网页看板开关](docs/assets/gui-settings-zh-CN.png)

### 通知偏好

打开「通知偏好」，查看示例预览，点击「保存通知偏好」即可生效，无需重启监视器。

- **提醒方式**　分别开关任务完成和待确认提醒，选择通知铃声。首次运行会跳过历史任务。以后重启时，可以只补发最近一条或跳过所有错过的提醒。
- **免打扰**　按电脑本地时间设置，支持跨午夜。时段内跳过的自动提醒不会补发，手动测试仍可发送。
- **通知内容**　勾选的字段会发送给 Bark。项目名只取工作目录最后一级，耗时在有记录时显示，完成时间使用中国时间（UTC+8）。回复摘要取最终回复的第一段，长度上限可选 80、160、320 或 500 个字符。处理敏感项目时，建议关闭项目名称和回复摘要。
- **发送失败**　每条任务完成提醒独立重试，间隔逐次延长，最多重试 6 次。

![通知偏好中的提醒开关、铃声、启动补发、免打扰时段和通知预览](docs/assets/gui-notifications-zh-CN.png)

### 关闭窗口

![最小化会保留正在运行的服务，退出会停止监视器和网页面板](docs/assets/gui-close-zh-CN.png)

### 网页看板（示例数据）

- **今日完成任务**按电脑本地时间统计今天完成的主对话轮次。以前创建的聊天也会计入，同一轮只算一次。
- **累计发送通知**统计 Bark 已接受的任务完成提醒、待确认提醒和测试通知。成功发送一次测试通知，只会让这一项加 1。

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
