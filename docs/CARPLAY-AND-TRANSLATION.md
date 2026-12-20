# v1.4 补充能力说明：歌词翻译 / 车载模式 / CarPlay / 悬浮歌词 / 小组件

## 已实现（本版 build 4）
- **歌词翻译（App 内译文副行 + 锁屏译文行）**：设置页「歌词翻译（译文副行）」开关，默认开。
  - App 内：当前句附近 5 行歌词缺译文时，用 Apple `Translation` framework（iOS 18.0+；Xcode 16 SDK 标记为 iOS 18）逐句翻译，译文以副行显示在原句下方。
  - 锁屏：当前句译文随 `ContentState.translation` 下发，锁屏卡当前句下方多显示一行译文；未译好 / 关闭开关时不显示。
  - 语言判断：原文中日韩字符占比 > 15% 视为中文 → 译为英文；否则视为英文 → 译为简体中文（zh-Hans）。
  - 限制：首次使用某种语言对时系统会请求下载语言包（需联网、可能需要用户确认）；语言包未就绪或语言不受支持时静默跳过，原文照常显示，不影响同步。译文缓存仅保存在 App 进程内（`LyricsCoordinator.translations`），重启后按需重译。
- **车载模式（无需任何 entitlement 的兜底）**：设置 → 「车载模式（横屏大字）」。全屏黑底、当前句 54pt 加粗、上一句 / 下一句 26pt、译文 26pt、底部进度条；轻点屏幕暂停/播放，左右滑切歌，进入时自动设置 `isIdleTimerDisabled` 防熄屏，退出恢复。Info.plist 已允许横屏（Portrait + LandscapeLeft + LandscapeRight）。

## 平台受限 / 仅预研，未在本版交付
- **CarPlay 原生车载界面**：第三方 App 在 CarPlay 上显示界面需要 Apple 审批的 `com.apple.developer.carplay-audio` entitlement（且需付费开发者账号 + 在 Apple 后台申请 CarPlay Audio App 权限，写明用途与审核通过后 Xcode 自动签名能力中才会出现该 entitlement）。免费 Apple ID 自签无法获得，本工程保持 iOS 17.0 + 无 entitlement 的自签分发路线，因此未启用 CarPlay scene。
  接入步骤（拿到 entitlement 后）：① 在 App ID 勾选 CarPlay Audio 能力并更新 provisioning profile；② Info.plist 增加 `UISceneConfigurations` 的 `CPTemplateApplicationSceneSessionRoleApplication` 与 `CPTemplateApplicationSceneDelegate`；③ 用 `CPNowPlayingTemplate` / `CPListTemplate` 展示当前句 + 译文（复用 `LyricsCoordinator.lyrics` 与 `translations` 数据源）。
- **跨 App 悬浮歌词**：iOS 不允许第三方 App 跨应用绘制系统级悬浮窗（沙盒限制，非越狱无法实现）。PiP（`AVPictureInPictureController`）理论可行：需要把歌词渲染成 `CMSampleBuffer` 提供 `AVSampleBufferDisplayLayer`，并配置 `AVAudioSession` 的 long-form video 模式——会与 Apple Music 的后台播放音频会话争抢控制权，实现复杂度高且极易被系统挂起，本版不做。
- **桌面 / 锁屏小组件（WidgetKit）**：需要新增独立 Widget Extension target 与 App Group 共享；当前 Live Activity 已覆盖锁屏与灵动岛，本版不做，排入 v1.5。
