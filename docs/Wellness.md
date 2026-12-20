# UsageReminder 0.9.0 Beta 4

## 使用与隐私

- 左键灵动岛可以记录一杯水、站立或专注。右键进入控制台。在「外观」开启悬停预览、选择主题，或将当前尺寸与主题保存到指定显示器。每个屏幕可以有不同样式，同时只展示一个灵动岛。
- 「今日概览」使用青绿、蓝、橙显示活动、护眼和饮水。三个目标默认未设。在「健康目标」自定义杯量、饮水目标、下班时间与总结开关。饮水自适应只在基础饮水提醒已启用时生效，会按剩余时间和杯数缩短间隔。未设置的目标不计入完成度。
- 「时间轴」可展开使用时段并纠正误判的休息。纠正调整休息次数及按时率，保留原始使用时段。热力图显示最近 52 周，按当日记录的目标着色。旧数据没有目标时留空。统计页可导出今日、近 7 天或近 30 天的 PNG，分享卡片不包含任务名、应用名、日历内容。
- 「通用」可按需开启合并提醒和智能时机。至少一项到期才会合并 60 秒内的其他提醒，手动延后优先。智能时机依靠系统空闲时长，持续操作最多等待 45 秒。它不读取输入内容。
- 「工作场景」按前台应用设置。阅读模式会把无操作时间计入使用，请按需切换。游戏和观影静音，演示隐藏灵动岛。编程保留护眼。原有全屏、日历、暂停与安静时段仍有优先权。
- 「工作节奏」支持任务名、自由正计时及每四次计时完成后的长休息。音景为本地合成循环音。专注结束后由用户发起休息。重启会清除临时计时。
- 「数据与同步」中 JSON 备份包含本地历史、偏好、任务名和应用绑定，请妥善保管。恢复会替换本地数据。删除本地历史不会删除独立备份、远端资料或其他设备的记录。要移除本机上传的汇总，请先清除云端汇总。
- 可选 iCloud 键值同步共享目标、杯量和站立、喝水、重复间隔。每台设备上传最多 365 天汇总，按设备显示以免重叠计时。任务名、应用列表、日历、权限不参与同步。开启时使用已有云端偏好，之后以最后写入为准。普通临时签名版本不启用同步。
- 快捷指令提供记录一杯水、开始专注、开始站立休息。测试包带有动作元数据，实际可见性需要在安装后验证。

## Build variants

Run `bash Tests/run.sh`, `bash build.sh`, then `bash Tests/ui.sh` in a logged-in session with full Xcode. The UI suite uses temporary data. Set `REMINDER_PREVIEW` to a local PNG path to capture the sample dashboard in both appearances.

The default build compiles the WidgetKit extension for arm64 and x86_64, but does not embed it. For a provisioned build use the matching identifiers in Info.plist and Widget/Info.plist. Register a shared app group ending in .UsageReminder, and enable iCloud key-value storage on the host. Set these environment variables outside source control.

| Variable | Value |
| --- | --- |
| REMINDER_IDENTITY | Signing identity present in the login keychain |
| REMINDER_APP_PROFILE | Host provisioning profile path |
| REMINDER_WIDGET_PROFILE | Extension provisioning profile path |
| REMINDER_ENTITLEMENTS | Host entitlements with the shared application group and iCloud key-value store identifier |
| REMINDER_WIDGET_ENTITLEMENTS | Widget entitlements with the same application group and App Sandbox |

Use the same team for both targets. Verify that the small, medium, large and focus widgets update after installation. The widget reads a local group snapshot including today's activity ranges, totals, focus deadline and seven daily durations. Verify iCloud on two Macs with distinct local histories before distribution. Release signing, notarization and publication are separate steps.
