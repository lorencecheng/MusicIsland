> **v1.4 修订（最高优先级，覆盖本文所有 v1.3 及更早的风格/布局描述）**：唯一主题「苹果白色玻璃」`whiteGlass`（明亮浅色 Liquid Glass；玻璃只在底部浮动胶囊栏与锁屏卡片）。`cine` / `glass` / `felt` / `mono` 全部下线，`IslandTheme(stored:)` 与宽容 `init(from:)` 一律回退 `.whiteGlass`。Live Activity：锁屏卡=上一句/当前句/下一句 + 进度 + 刷新键；灵动岛展开=上/当前/下三行 + 上一首/暂停·播放/下一首三键（`Shared/LiveActivityIntents.swift`，`LiveActivityIntent`）；紧凑=左当前句步进窗口 + 右封面；极简=封面 + 进度环。App 主界面为浅色：Large Title 墨色、封面/歌名/歌词直接落在浅色光晕底、外观/设置在一张不透明白卡里、底部浮动玻璃胶囊栏放唯一主按钮。App 图标 1024×1024 由 `tools/generate_icon.py` 生成。构建号 build 3。

# MusicIsland · 工程规格书（丞相下发版 v1.0）

> **v1.6 修订（build 6，最高优先级，覆盖下文全部版本描述）**：① 后台进度：`NowPlayingMonitor` 以 MediaRemote 每秒轮询为主（前后台一致），原始 `currentPlaybackTime` 不变时用连续性锚点补间而不重锚；`isPlaying` 综合 remote rate / 原始推进 / playbackState；诊断页 4 行显示来源、冻结标志、状态、playing、MR、锚点。② 歌词来源扩展为 LRCLIB → 网易云（含 tlyric 译文）→ QQ 音乐 → 酷狗（LRC）；匹配统一做繁简折叠、去版本后缀、多查询变体与分档时长容差（≤3s 强信号，放宽至 ≤15s）。③ 设置页「搜索歌词（多源）」候选列表点选后绑定到当前歌曲并持久化（歌名+歌手）；支持 .lrc 文件导入；无歌词空态显示歌名+「暂无歌词」。

>
> **v1.6 完整体补充（build 6）**：④ 白玻璃升级：全屏封面取色模糊光晕背景；`musicIslandGlass` 封装 iOS 26 原生 Liquid Glass（`glassEffect(.regular.tint(...).interactive())`）并在旧系统回退 Material 高光描边；锁屏 `ThemeSurface` 增加封面色 tint、顶部镜面高光、双层折射描边；CI 使用 `macos-26`。⑤ App 图标 v2（无文字、灵动岛声波 + 蓝色进度）。⑥ `SyncedLyrics.offset` 叠加每首歌持久化偏移（±0.5s/次，±5s 封顶），`index(at:)` 与窗口构建共用，不改 `anchorElapsed/anchorDate`；`simplifiedEnabled` 默认开启，`ChineseScriptConverter` 轻量繁→简映射在 Coordinator 输出层统一应用，确保四端一致。⑦ 主界面歌词弹簧过渡、进度条柔光、`sensoryFeedback`；设置页诊断折叠为 DisclosureGroup。
>

> **v1.5 修订（build 5，最高优先级，覆盖下文全部版本描述）**：① 进度不同步修复：`NowPlayingMonitor` 四源解析（`currentPlaybackTime` → 私有 MediaRemote 弱链接 → `MPNowPlayingInfoCenter.nowPlayingInfo` → 持久化连续性锚点），同一份 `TrackSnapshot(elapsed, capturedAt)` 驱动 App 内 / 锁屏卡 / 灵动岛展开 / 紧凑 / 车载；刷新键先 `refreshNow()` 再重载重锚。② 锁屏封面修复：ContentState 预算 3800B、优先保内嵌封面（`ArtworkStore.inlineThumbnailCandidates` 多档候选），封面四路兜底（nowPlayingItem → nowPlayingInfo → MediaRemote → iTunes Search）。见 `docs/PROGRESS-SYNC-FIX.md`。



> 本文件是唯一方案依据。兵部按 1:1 落地，吏部按第 9 节验收，不得自行增删功能、改文件名、换风格。
> **当前版本 v1.3**：视觉风格列为用户裁决后只剩 2 套——胶片沙龙 `cine`（默认）与液态玻璃 `glass`；v1.2 的 `felt` / `mono` 已下线（见 §13）。

## 1. 产品定义

一个 iOS 原生 App：读取 **Apple Music** 当前播放的歌曲，自动从 **LRCLIB** 匹配逐行歌词，并以 **Live Activity（灵动岛 + 锁屏）** 常驻展示「单行滚动的当前句」。

已由用户确认的三条硬需求：

1. 交付**完整可编译的 Xcode 工程**（主 App target + Live Activity Widget Extension target）；
2. 歌词来源为三方库 **LRCLIB**，无需 API Key，按歌名/歌手/时长自动匹配；
3. **灵动岛内只显示单行滚动当前句**（不做多行堆叠）。

## 2. 技术架构与数据流

```
Apple Music（系统 App）
   │  MPMusicPlayerController.systemMusicPlayer（轮询 0.5s + 播放通知）
   ▼
NowPlayingMonitor ──TrackSnapshot(title/artist/album/duration/elapsed/isPlaying/artwork)
   │
   ├─► LRCLIBClient（/api/get → /api/search），本地磁盘缓存
   │        └─► LRCParser → SyncedLyrics
   ▼
LyricsCoordinator（每 0.5s tick）
   ├─► 计算「歌词窗口」LyricWindowBuilder.build(...)
   ├─► ArtworkStore 把封面写入 App Group 容器，只把文件名塞进 ContentState
   └─► LiveActivityController → Activity<LyricsActivityAttributes>.update(...)
            ▼
   Widget（Live Activity）：TimelineView 按 Date 自行推导当前行 + 滚动 + 进度
```

**关键设计**：Live Activity 的 ContentState 有 4KB 上限，且系统对更新频率有限额。因此 **不做「每秒推一次当前行」**，而是推 **8 行滑动窗口**，Widget 侧用 `TimelineView(.periodic)` + `anchorDate/anchorElapsed` 自己算当前行与滚动位移。App 只在「切歌 / 暂停播放 / 拖动进度 / 窗口快用完」时推送。

## 3. 文件清单（必须严格一致，不得改名、不得增删）

```
MusicIsland/                                  ← 工程根目录
├── MusicIsland.xcodeproj/project.pbxproj
├── project.yml                               ← XcodeGen 备用描述（与 pbxproj 等价）
├── README.md                                 ← 构建/运行/真机调试/已知限制
├── docs/SPEC.md                              ← 本文件
├── Shared/                                   ← 同时编译进两个 target
│   ├── LyricModels.swift                     ← 已定稿，禁止修改
│   ├── LyricsActivityAttributes.swift        ← 已定稿，禁止修改
│   └── IslandTheme.swift                     ← 已定稿，禁止修改
├── MusicIsland/                              ← 主 App target（Bundle: com.lorence.musicisland）
│   ├── MusicIslandApp.swift
│   ├── RootView.swift
│   ├── NowPlayingMonitor.swift
│   ├── LyricsProvider.swift
│   ├── LRCLIBClient.swift
│   ├── LRCParser.swift
│   ├── LyricsCoordinator.swift
│   ├── LiveActivityController.swift
│   ├── BackgroundKeepAlive.swift
│   ├── ArtworkStore.swift
│   ├── SettingsView.swift
│   ├── ThemeGalleryView.swift
│   ├── Info.plist
│   ├── MusicIsland.entitlements
│   └── Assets.xcassets/（AppIcon / AccentColor）
└── MusicIslandLiveActivity/                  ← Widget Extension（Bundle: com.lorence.musicisland.LiveActivity）
    ├── LyricsLiveActivityBundle.swift
    ├── LyricsLiveActivity.swift
    ├── LyricTimeline.swift
    ├── MarqueeText.swift
    ├── ThemeStyles.swift
    ├── IslandExpandedView.swift
    ├── IslandCompactViews.swift
    ├── LockScreenLyricsView.swift
    ├── Info.plist
    └── MusicIslandLiveActivity.entitlements
```

### 3.1 每个文件的职责与必须导出的类型

| 文件 | 必须导出的类型 / 入口 | 职责要点 |
|---|---|---|
| `MusicIslandApp.swift` | `@main struct MusicIslandApp: App` | 注入 `AppModel`，`.onChange` 处理后台/前台，禁在 App 层写业务逻辑 |
| `RootView.swift` | `struct RootView: View` | 四段式：当前播放卡 / 歌词预览 / 风格画廊入口 / 设置入口；底部主按钮「开启 / 关闭灵动岛歌词」 |
| `NowPlayingMonitor.swift` | `@MainActor @Observable final class NowPlayingMonitor` | 轮询 `MPMusicPlayerController.systemMusicPlayer`（0.5s Timer），必须 `beginGeneratingPlaybackNotifications()`；对外暴露 `snapshot: TrackSnapshot?`、`authorizationDenied: Bool` |
| `LyricsProvider.swift` | `protocol LyricsProvider`、`enum LyricsError`、`struct LyricsQuery` | 抽象层，便于将来换源；错误要可读中文 |
| `LRCLIBClient.swift` | `final class LRCLIBClient: LyricsProvider` | 见 4.2；磁盘缓存 + 请求节流（同一 key 10 分钟内不重复请求） |
| `LRCParser.swift` | `enum LRCParser { static func parse(_:) -> SyncedLyrics }` | 见 4.3 |
| `LyricsCoordinator.swift` | `@MainActor @Observable final class LyricsCoordinator` | 组合 monitor + provider + activity，做 0.5s tick 决策（见 4.5） |
| `LiveActivityController.swift` | `@MainActor final class LiveActivityController` | Activity 生命周期：`start / update / end / endAll`；判断 `ActivityAuthorizationInfo().areActivitiesEnabled` |
| `BackgroundKeepAlive.swift` | `@MainActor final class BackgroundKeepAlive` | 静音音频 + `.playback` + `.mixWithOthers`，保证 App 后台存活以继续推送 |
| `ArtworkStore.swift` | `enum ArtworkStore` | 把封面的 JPEG 写入 App Group 容器，返回文件名；裁剪到 300pt 内；自动清理旧文件 |
| `SettingsView.swift` | `struct SettingsView: View` | 滚动开关、后台保活开关、重新匹配、手动粘贴 LRC、清缓存、LRCLIB 状态 |
| `ThemeGalleryView.swift` | `struct ThemeGalleryView: View` | 两套风格（胶片沙龙 / 液态玻璃）的**真实渲染预览**（与 Widget 同源的 palette 与排版），单选即生效 |
| `LyricsLiveActivityBundle.swift` | `@main struct LyricsLiveActivityBundle: WidgetBundle` | 只放一个 `LyricsLiveActivity()` |
| `LyricsLiveActivity.swift` | `struct LyricsLiveActivity: Widget` | `ActivityConfiguration`：`DynamicIsland` 四个区域 + `LockScreenLyricsView` |
| `LyricTimeline.swift` | `enum LyricTimeline` | 纯函数：`current(state:at:) -> Line?`、`next`、`progress`，Widget 与 App 预览共用 |
| `MarqueeText.swift` | `struct MarqueeText: View` | 单行滚动（见 4.6） |
| `ThemeStyles.swift` | `struct ThemeSurface`、`enum Typography` | 两套风格的背景/描边/装饰层；`Typography` 统一用 `UIFont` 构建，SwiftUI 用 `Font(uiFont)` |
| `IslandExpandedView.swift` | `struct IslandExpandedView: View` | 灵动岛长条（展开态） |
| `IslandCompactViews.swift` | `struct IslandCompactLeading / IslandCompactTrailing / IslandMinimal: View` | 紧凑态三块 |
| `LockScreenLyricsView.swift` | `struct LockScreenLyricsView: View` | 锁屏卡片（横向更宽，可显示上一句/下一句） |

## 4. 关键技术约束（照着写，不要"优化"）

### 4.1 Apple Music 读取

* `import MediaPlayer`，`MPMusicPlayerController.systemMusicPlayer`。
* **必须**调用 `player.beginGeneratingPlaybackNotifications()`，否则收不到 `.MPMusicPlayerControllerNowPlayingItemDidChange` / `.MPMusicPlayerControllerPlaybackStateDidChange`。
* 轮询 0.5s（`Timer.publish` 或 `Task.sleep` 循环）读：`nowPlayingItem.title / artist / albumTitle / playbackDuration / artwork`、`currentPlaybackTime`、`playbackState`（`.playing`）。
* 拿不到数据时 `snapshot = nil`，UI 显示引导：「请先在 Apple Music 里播放一首歌」。
* Info.plist 必须含 `NSAppleMusicUsageDescription`。
* **诚实标注**：本方案只能读系统 Apple Music / 音乐 App，读不到 Spotify、网易云等第三方 App（README 写明）。

### 4.2 LRCLIB

```
GET https://lrclib.net/api/get?track_name=<t>&artist_name=<a>&album_name=<al>&duration=<sec>
GET https://lrclib.net/api/search?track_name=<t>&artist_name=<a>
```
* 必须带 `User-Agent: MusicIsland/1.0 (iOS Live Activity lyrics; contact: <bundle id>)`——LRCLIB 要求标识客户端。
* 优先 `/api/get`（精确）；404 → `/api/search`，在结果里挑（v1.1 修订：`±2s` 时长校验由**客户端本地执行**，不依赖曲库侧）：
  1. `syncedLyrics != nil`；
  2. 标题归一化后相等（`TrackSnapshot.normalize`）；
  3. `|duration - item.duration| <= 3`；多条时取差值最小。
* 返回体字段：`id, trackName, artistName, albumName, duration, instrumental, plainLyrics, syncedLyrics`。`instrumental == true` → 返回纯文本「纯音乐 · 无歌词」。
* 超时 8s，失败重试 1 次（退避 1s）；网络错误与「未匹配」要区分文案。
* 缓存：`Caches/Lyrics/<sha or cacheKey>.json`，命中直接返回，10 分钟内不重复打网络。

### 4.3 LRC 解析

* 支持 `[mm:ss.xx]` / `[mm:ss.xxx]` / `[mm:ss]`，一行多时间戳（`[00:12.00][01:20.00]歌词`）展开成多行。
* 支持元信息 `[ti:] [ar:] [al:] [offset:+/-毫秒]`；`offset` 写入 `SyncedLyrics.offset`（**注意符号**：LRC 的 `offset=+500` 表示歌词提前 0.5s，本工程 `offset` 正值表示提前，故 `offset = ms/1000`）。
* 支持增强 LRC 的 `<\d+:\d+\.\d+>` 字级标签 → 直接剔除。
* 空行、纯空白行保留（用于间奏留白），文本做 trim。
* 结果按 time 升序排序；解析后若无任何时间轴行 → `isSynced = false`，走纯文本兜底。

### 4.4 Live Activity 数据

* `ContentState` 只能用 `Shared/LyricsActivityAttributes.swift` 里已定稿的字段，**不得新增字段**（吏部会逐字段核对）。
* 封面：不允许在 Widget 里发网络请求。App 侧把封面 JPEG 写入 `App Group/Artwork/<文件名>.jpg`，`ContentState.artworkFileName` 只传文件名；Widget 用 `UIImage(contentsOfFile:)` 读取，失败就退化为 accent 色块 + 音符。
* `Activity.request(attributes:content:pushType: nil)`；`staleDate` 设 `now + 15min`；`relevanceScore` 1.0。
* 更新用 `await activity.update(ActivityContent(state:staleDate:))`；iOS 17 以上。

### 4.5 LyricsCoordinator 的推送决策（每 0.5s tick）

推送一次 update，当且仅当满足任一：

1. `snapshot.cacheKey != lastKey`（切歌）→ 若已有 activity 且 trackKey 不同：`end` 旧的 + `start` 新的；
2. `isPlaying` 变化；
3. 进度漂移：`abs(实际 elapsed - state.elapsed(at: now)) > 2.0`（拖动进度条）；
4. `state.windowIndex(at: now) >= LyricWindowBuilder.refreshThreshold`（窗口快用完前重建）；
5. 新歌词/主题发生变化。

其余时刻**不推送**，避免触发系统限额。所有推送在主线程串行，加 `isPushing` 防重入。

### 4.6 单行滚动（MarqueeText）

* 签名：`MarqueeText(text:uiFont:color:playhead:speed:gap:mode:)`（v1.1 修订：标签由 `font` 改为 `uiFont`，避免与 SwiftUI `Font` 混淆），`playhead` = 当前行开始时刻（由 `LyricTimeline` 给出）→ 保证换行后从 0 起滚。
* 宽度测量与渲染必须同源：`Typography` 用 `UIFont` 构建，渲染 `Text(...).font(Font(uiFont))`，测量 `(text as NSString).size(withAttributes: [.font: uiFont]).width`。
* 文本宽度 ≤ 容器宽：静止显示；否则双份文本 + `HStack(spacing: gap)` 位移，`offset = -(t * speed).truncatingRemainder(dividingBy: textWidth + gap)`，首尾各加 12pt 渐变遮罩。
* `mode == .pixel(tick: 0.1)` 用 `TimelineView(.periodic(from:by:0.1))`；`mode == .fade` 只用 `contentTransition` 淡入淡出（系统降频时的兜底）。
* **不得**使用 `withAnimation(.linear.repeatForever)`（Widget 里不生效）。

### 4.7 后台存活

* `AVAudioSession.setCategory(.playback, mode: .default, options: [.mixWithOthers])` + `setActive(true)`；播放 1 秒静音 WAV（代码内用 `AVAudioFile`/`AVAudioPCMBuffer` 生成，避免引入资源文件），`numberOfLoops = -1`。
* `.mixWithOthers` 是**硬要求**，否则会掐掉 Apple Music。
* 设置页开关，默认开；文案标注「实验性：保活用于后台持续同步歌词，App Store 审核存在风险」。

### 4.8 工程与编译

* Xcode 15+，`IPHONEOS_DEPLOYMENT_TARGET = 17.0`，`SWIFT_VERSION = 5.0`，SwiftUI 生命周期，**零第三方依赖**。
* 两个 target 都链接 `Shared/` 下 3 个文件（Widget target 也要编进 `LyricModels / LyricsActivityAttributes / IslandTheme`）。
* App target 需 `PBXCopyFilesBuildPhase`（dstSubfolderSpec = 13，Embed Foundation Extensions）嵌入 `.appex`，并配置 `PBXTargetDependency`。
* **依赖方向固定为 App → Widget**（v1.1 修订）：`PBXTargetDependency` 与 `PBXContainerItemProxy` 挂在 App target 上、指向 Widget target，保证 Extension 先构建；Widget target 的 `dependencies` 必须为空。
* Widget target 必须开 `APPLICATION_EXTENSION_API_ONLY = YES`，因此 Widget 侧不得出现任何 App-only API（如 `UIApplication.shared`）。
* App Info.plist：`NSSupportsLiveActivities = true`、`NSSupportsLiveActivitiesFrequentUpdates = true`、`UIBackgroundModes = [audio]`、`NSAppleMusicUsageDescription`、`UILaunchScreen = {}`。
* Widget Info.plist：`NSExtension.NSExtensionPointIdentifier = com.apple.widgetkit-extension`、`CFBundleDisplayName = MusicIsland`。
* 两 target 的 entitlements 均含 `com.apple.security.application-groups = [group.com.lorence.musicisland]`。
* `DEVELOPMENT_TEAM` 留空、`CODE_SIGN_STYLE = Automatic`，README 里写清「换成你自己的 Team 与 App Group」。
* `project.yml` 需与 pbxproj 等价（XcodeGen 可重新生成）。

## 5. 灵动岛 / 锁屏 视觉规范

所有区域都从 `IslandStyles.palette(theme)` 取色，风格差异只体现在 `ThemeStyles` 的背景与装饰层。

### 5.1 展开态（Expanded，约 371×160 的底盘）

```
┌─────────────────────────────────────────────┐
│ [封面 44×44]  歌名（13pt 粗）       2:03    │
│               当前句（16pt 滚动，1 行）      │
│               下一句（12pt 次色，1 行截断）  │
│  ▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁ 0:41   │
└─────────────────────────────────────────────┘
```
* `.activityBackgroundTint(palette.fill[0])` + 自定义渐变 `ThemeSurface`；圆角 `palette.cornerRadius`；上下 1px 描边（`strokeTop/strokeBottom`）。
* 底部进度条高 2pt，圆角 1；轨道 `faint`，进度 `accent` 从左往右，带 12pt 同色发光。
* `keylineWidth` 用 0；整体留白 14pt。

### 5.2 紧凑态

* `compactLeading`：封面 20×20（圆角 6）+ 播放中时右上角 3pt accent 圆点；无封面则 accent 音符。
* `compactTrailing`：12pt 进度环（`Circle().trim`，stroke 2pt，`accent`）+ 环内 7pt 音符；两套风格共用同一进度环。
* `minimal`：4 根 1.5pt 竖条波形（高度按时间正弦变化，`TimelineView` 驱动，±20% 幅度），accent 色。

### 5.3 锁屏卡片

* 宽度自适应，高度由内容撑开（`frame(minHeight: 132)`，实测约 164 pt）：左封面 56×56、右侧歌名/歌手，中间单行滚动当前句（17pt）+ 下一句（12pt 次色），最底进度 + 时间；内边距 16，区块间距 12。
* （v1.2）不得再用固定 `frame(height: 132)` 压扁内容——56 封面 + 歌词两行 + 进度行 + 间距 + 上下 16 内边距的固有高度约 164，硬压会导致上下溢出裁切。

### 5.4 两套风格的差异化（必须肉眼可分）

| 风格 | 背景 | 字体 | 专属装饰 |
|---|---|---|---|
| 胶片沙龙 `cine`（默认） | 暖褐到近黑竖向渐变（#211710→#050403） | 衬线（`UIFontDescriptor.withDesign(.serif)`） | 上下 0.5pt 遮幅线 + 四角暗角（径向黑色渐变）+ 琥珀色 1pt 内描边 |
| 液态玻璃 `glass` | 冷调深蓝渐变 + 左上 45° 高光斑 | SF 无衬线，字距 -0.2 | 顶部白色 0.28→0.04 渐变描边 + 内层 1pt 高光高亮线 + 玻璃反光斜条（15° 白色 3% 渐变） |

> v1.3 备注：原第三、四套风格（毛毡布艺 `felt`、极简黑白 `mono`）按用户裁决下线，对应枚举 / 调色板 / 装饰层 / 竖线 / 横条进度分支全部移除，不得在任何视图中残留引用。
> 持久化回退：`IslandTheme(stored:)` 与自定义 `init(from:)` 遇到无法识别的旧 rawValue（含 `felt` / `mono`）一律回退到 `IslandTheme.fallback`（= `.cine`），`LyricsCoordinator.init` 启动时把回退值写回 App Group，不崩溃、不卡死旧活动解码。

> 主观偏好项（吏部仅备注）：字重、留白、装饰浓度可在不改结构的前提下微调。

## 6. 交互

* 主按钮：`开启灵动岛歌词` ↔ `关闭`；未播放时禁用并提示。
* 风格画廊：2 张卡片横向滚动（胶片沙龙 / 液态玻璃），选中即写入 `UserDefaults(suiteName: appGroup)` 并立刻 update 正在进行的 Activity。
* 手动粘贴歌词：Sheet 内 TextEditor，接受 LRC 或纯文本，覆盖当前歌缓存。
* 设置页显示：LRCLIB 最近一次请求状态、缓存歌曲数、清缓存、保活开关、滚动开关。

## 7. 文案与本地化

全部中文，术语保持一致：「灵动岛歌词」「当前句」「保活」。英文仅用于代码标识。

## 8. 交付物

1. 上述完整工程目录（可直接 `open MusicIsland.xcodeproj`）；
2. `README.md`：环境要求、签名/App Group 修改步骤、运行步骤、如何验证灵动岛、两套风格说明、已知限制（Live Activity 刷新频率、第三方播放器不支持、保活审核风险、LRCLIB 曲库覆盖率）。
3. 不得引入图片/音频等二进制资源文件（封面由运行时下载，心形图标用 SF Symbols）。

## 9. 验收标准（吏部按此逐条打分）

**硬性错误（必须整改）**

1. 文件清单与第 3 节完全一致，pbxproj 里的每个 `PBXFileReference` 都能在磁盘上找到；
2. 两个 target 的 Sources 均包含 `Shared/` 三件套，Widget target 额外包含 8 个 widget 文件，App target 额外包含 12 个 app 文件；
3. 引用的 `ContentState` 字段全部存在且类型匹配（`window: [WindowLine]`、`theme: IslandTheme`…）；
4. 没有任何第三方依赖、没有 `#Preview` 之外的非 17.0 API；`@Observable` 需 `import Observation`（或用 `@available` 保护）；
5. Info.plist / entitlements key 与 4.8 一致，App Group ID 与 `MusicIslandConfig.appGroupID` 一致；
6. Live Activity 的 4 个 Dynamic Island 区域 + 锁屏视图全部实现，且都使用 `palette`；
7. `MarqueeText` 满足 4.6（宽度测量与渲染同源、无 repeatForever）；
8. 无强制解包 `!`、无 `try!`，网络在主 actor 外执行；
9. 中文文案无乱码，无 TODO / 占位实现；
10. README 覆盖 5 个必备小节。

**主观偏好（仅备注）**：字重、间距、动效幅度、文案措辞。

## 10. 禁止事项

* 不得修改 `Shared/` 三个契约文件（如需新增字段，回报丞相裁决）；
* 不得新增文件（除非回报并说明理由）；
* 不得使用私有 API、不得调用 `MPNowPlayingInfoCenter` 冒充系统正在播放；
* 不得用 `UIApplication.shared.backgroundTask` 替代保活逻辑；
* 不得为了"能跑"而删掉任一灵动岛区域或两套风格中的任一套（v1.3 起风格以 §5.4 两套为准）。

## 11. v1.1 修订记录（丞相裁定，吏部质检后）

| # | 修订点 | 依据 |
|---|---|---|
| 1 | `MarqueeText` 参数标签定为 `uiFont:`（原写 `font:`） | 与 SwiftUI `Font` 区分，避免调用点歧义；吏部 P2-4 |
| 2 | `/api/get` 的 `±2s` 时长校验明确由客户端本地执行 | 吏部 P2-2，责任方写死 |
| 3 | 依赖方向固化为 App → Widget，Widget `dependencies` 必须为空 | 吏部 P1-1，原规格未写方向 |
| 4 | Widget target 必须 `APPLICATION_EXTENSION_API_ONLY = YES` | 吏部方案监督意见 3 |
| 5 | 保活音频允许「代码内合成 WAV 字节流写入缓存目录」，不限定 `AVAudioFile/AVAudioPCMBuffer` | 吏部方案监督意见 2，实现等价 |
| 6 | 歌词加载与「Live Activity 是否开启」解耦：只要在播放就要加载歌词供首页预览 | 丞相自检发现体验断链 |
| 7 | 对 `@Observable` 对象的属性取 Binding 必须用 `@Bindable` | 吏部 P0-1 |
| 8 | 保活/滚动开关：主题与滚动开关存 App Group（Widget 需读），保活开关存 standard（仅 App 用） | 兵部A 取舍说明，裁定保留 |

## 12. v1.2 修订记录（用户新增两项需求：四风格截图 + 无电脑安装路径）

| # | 修订点 | 依据 |
|---|---|---|
| 1 | `MonoLeadingBar` 接入三处：`IslandExpandedText`（高 16）、`LockScreenLyricsView`（高 17）、`ThemeGalleryView.previewMock`（高 12） | 用户要求截图含「竖线」细节；原实现只定义未接线，属规格未落地 |
| 2 | 锁屏卡片取消固定 `frame(height: 132)`，改 `frame(minHeight: 132)`，自然高度约 164 | 原固定高度小于内容固有高度（≈164），会上下溢出；截图必须与真实渲染一致 |
| 3 | `MusicIslandConfig.appGroupID` 改为运行时解析：`Info.plist[MusicIslandAppGroup]` → `Info.plist[ALTAppGroups].first` → `defaultAppGroupID` | 用户只有 iPhone、需自签；AltStore/SideStore 会把 group 改名为 `group.<id>.<TeamID>` 并写入 `ALTAppGroups`，写死常量会取不到容器 |
| 4 | 新增 `docs/screenshots/`：四风格对比图 + 单风格图 + `preview.html` + `tools/render_style_previews.py` | 用户要求「四套风格全部出截图」，且必须与代码 token 1:1 |
| 5 | 新增 `.github/workflows/build.yml`、共享 scheme `MusicIsland.xcscheme`、`docs/INSTALL-WITHOUT-MAC.md` | 用户无 Mac，需要 GitHub Actions 出未签名 IPA + 手机端自签安装说明 |
| 6 | README 增补第 8/9 节；`tools/check_project.py` 增补 (e) 依赖方向 / (f) 工作流 / (g) 共享 scheme / (h) 截图 token 源，并把 appGroupID 校验改为读 `defaultAppGroupID` | 与上两条配套 |

### 12.1 截图规范（兵部D 执行，吏部核对）

* 渲染工具：本机 `/usr/local/bin/chromium` + Playwright（`executable_path="/usr/local/bin/chromium"`）；字体替代：iOS SF Pro → `Noto Sans CJK SC`，iOS New York → `Noto Serif CJK SC`（图上须标注这是近似替代）。
* 颜色、圆角、字号、间距、装饰层参数**只能**取自 `Shared/IslandTheme.swift`（`IslandStyles.palette`）、`MusicIslandLiveActivity/ThemeStyles.swift`、`IslandExpandedView.swift`、`IslandCompactViews.swift`、`LockScreenLyricsView.swift`、`MusicIsland/RootView.swift`、`ThemeGalleryView.swift`，不得另起美术风。
* 每套风格必须展示 4 个面：灵动岛展开态（371 宽）、紧凑态 + 极简态、锁屏卡片（341 宽）、主界面预览（393×852 iPhone 画幅）。
* 固定演示数据：歌名「晚风经过的信号塔」，歌手「陈屿」，专辑「城市夜航」，时长 252s，进度 67s（1:07，剩余 3:05，进度 26.6%）；当前句为超过 250pt 的长句（体现单行滚动，截图取滚动到约 28% 处的中间态），下一句「窗外的风 替我说了晚安」。
* 交付：`docs/screenshots/styles-compare.png`（总对比图）、`style-01-cine.png`、`style-02-glass.png`（单风格行图；v1.3 起 felt / mono 两图已删）、`preview.html`（可复现源文件）、`tools/render_style_previews.py`（生成脚本）。

### 12.2 无电脑安装路径（兵部C 执行，吏部核对事实）

* 首选：GitHub Actions `macos-15` runner → `xcodebuild archive ... CODE_SIGNING_ALLOWED=NO` → 打 `Payload/` 成未签名 IPA → `actions/upload-artifact@v4` + `gh release create` 生成 Release 附件直链（手机 Safari 可直接下载）。
* 必配：共享 scheme `MusicIsland.xcscheme`（CI 里 `-scheme MusicIsland` 必须存在）；`workflow_dispatch` 提供可选 `bundle_id` 输入（替换 pbxproj 两处 Bundle ID 与两处 entitlements / `IslandTheme.swift` 的 group id）。
* 安装端必须如实说明：免费 Apple ID 自签（7 天有效、每设备 3 个 App、仅限本人设备）；SideStore 首次安装需一次电脑配对；Feather / ESign 可纯手机端签名；付费开发者账号（99 美元/年）证书 1 年；Apple 官方能力表（Supported capabilities (iOS)）中 App Groups 与 Background modes 对免费 Apple Account 也打勾，但 SideStore/AltStore 会改名 group，需依赖 `ALTAppGroups` 解析；Live Activities 本身无专门 entitlement（仅 Info.plist 键 `NSSupportsLiveActivities`），自签能否生效取决于签名工具是否保留并重签了扩展 target。

## 13. v1.3 修订记录（用户裁决：只保留 cine / glass 两套风格）

| # | 修订点 | 依据 |
|---|---|---|
| 1 | `IslandTheme` 只留 `case cine` / `case glass`；`displayName` / `subtitle` / `symbolName` / `marqueeSpeed`（27、30）只保留两支 | 用户裁决砍掉 felt / mono |
| 2 | `IslandStyles.palette` 删除 felt / mono 两套调色板；`IslandPalette` 删除 `stitched`（felt 专用）与 `letterbox`（只写未读的死字段） | 同上 |
| 3 | 新增 `IslandTheme.fallback = .cine`、`IslandTheme(stored:)` 宽松构造与自定义 `Decodable` 初始化：旧 rawValue（`felt` / `mono`）一律回退 `.cine`；`LyricsCoordinator.init` 读回值时若为脏值即写回默认 | 主题持久化遇旧值需安全回退；旧 Activity 的 ContentState 解码不得失败 |
| 4 | `ThemeStyles.swift`：删除 `feltDecorations` / `monoDecorations` / `stitchBorder` / `patches` / `patch` / `SeededRandom` / `MonoLeadingBar`；`backgroundFill` 恒为竖向渐变；`decorations` / `innerBorder` 仅 cine、glass 两支 | 专属绘制代码随风格下线 |
| 5 | `IslandCompactViews`：删除 `monoProgress`（14×3 横条），两套风格共用 12pt 圆环 | 同上 |
| 6 | `IslandExpandedText` / `LockScreenLyricsView`：删除 mono 行首竖线包裹 HStack，`MarqueeText` 直接占满整行；`ThemeGalleryView.previewMock` 删除 1×12 竖线与 mono 纯黑背景分支，仅 2 张风格卡 | 同上 |
| 7 | 截图与文档同步为两套：`preview.html`、`render_style_previews.py`、`docs/screenshots/README.md` 只留 cine / glass；产出 `styles-compare.png`（2 格纵向总图）+ `style-01-cine.png` + `style-02-glass.png`，删除 `style-03-felt.png`、`style-04-mono.png`；`tools/check_project.py` 的 (h) 与风格残留断言同步 | 用户要求重新出图并与源码 token 逐项一致 |
| 8 | `README.md` 第 6 节风格表只留两套；版本号顺延至 1.3，zip 为 `MusicIsland-iOS-1.3.zip` | 交付口径 |
