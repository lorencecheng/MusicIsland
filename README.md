# MusicIsland（v1.7.0 · build 9 · 苹果白色玻璃）

> **v1.7.2 真机 4 缺陷修复（build 9，12-21 晚 build-212 真机复测反馈，覆盖下文旧说明）**：① **锁屏实时活动卡整张空白（P0）**：v1.7 把锁屏卡包进了 `TimelineView`，而真机确认 Live Activity 在锁屏/黑屏下不执行 TimelineView → 闭包体从未求值，整卡（歌词/进度/时间/空态）全消失、只剩系统毛玻璃。现锁屏卡**直接同步渲染**，歌词行由 App 逐句切换立即推送 + 播放中 2.5s 心跳补推，进度/时间仍由系统 `Text(timerInterval:)`/`ProgressView(timerInterval:)` 自走；无逐行歌词时显示「暂无歌词」+「打开 MusicIsland 匹配歌词」明确空态。② **灵动岛极简态只剩单字「孩」/「路」**：步进窗口把歌词行里的空格当字符计入（歌词行如「那一夜那個女孩 她再也不會回來」含空格断句），窗口滑到「空格+字」时只剩 1 个可见字。现 `compactSnippet` 先剔除全部空白字符再切窗；极简态 2 字窗改 10pt 加粗 + `fixedSize` 防容器压成单字；无歌词窄窗显示「无词」。③ **负一屏/桌面小组件「暂无正在播放」**：App Group 桥接加固——候选 group 顺序为 Info `MusicIslandAppGroup` → **进程签名 entitlements**（SecTask 读 `com.apple.security.application-groups`，自签改名也能拿到真实 group）→ `ALTAppGroups` → 默认；主 App 逐候选镜像写（UserDefaults + `synchronize()` + 容器 JSON 文件），扩展逐候选扫两条通道取最新；歌词未匹配也落快照；设置页「诊断（开发者）」新增「小组件桥接」诊断行。④ 设置页「播放」分组核实存在（首组 5 行），无需改动。版本 1.7.0 build 9（CURRENT_PROJECT_VERSION 8→9）；预览 mock 极简态文案同步。

> **v1.7.1 UI 精简（build 8，12-21 候选包界面反馈修订，覆盖下文旧说明）**：① **首页去单主题说明卡**：移除「苹果白色玻璃｜唯一外观 · 明亮通透 · 系统级玻璃」整行（全 App 只有一个主题，无需展示说明），白卡只保留「设置」入口；② **首页去重复**：移除歌词区下方与设置页重复的内联偏移 ± 行，统一收敛到设置页「歌词偏移校准」；③ **设置页逐项清理**：移除无效的「像素滚动歌词」开关（P3/P8 已裁决不做滚动，开关无读取点）、移除低价值「歌词源状态」行、「缓存歌曲 N 首」并入「清空歌词缓存」行尾、诊断折叠进「诊断（开发者）」分组、精简过时说明文案；分组为 播放 / 歌词偏移校准（按歌曲记住）/ 歌词匹配 / 诊断（开发者）；④ 版本 1.7.0 build 8（MARKETING_VERSION 不变，CURRENT_PROJECT_VERSION 7→8）；⑤ 预览图更新 style-01-white-glass.png，新增 v17-settings.png（设计 mock）。
> **v1.7 修复与新增（build 7，最高优先级，覆盖下文旧说明）**：
> ① **锁屏/灵动岛不再依赖 Widget 端 TimelineView 秒级 tick**：真机证实 Live Activity 的 `TimelineView` 在锁屏/黑屏下不执行。锁屏已播/剩余时间改用系统自走的 `Text(timerInterval:countsDown:)`，进度条改用 `ProgressView(timerInterval:countsDown:)`；App 端 `LyricsCoordinator` 在「当前行变化、每 2.5s 心跳、封面后到、播放/暂停、回到前台/deep link」时主动 `activity.update`，`push` 前先 `monitor.refreshNow()` 再取同一时刻 `anchorDate`/`anchorElapsed`；`BackgroundKeepAlive` 改 `volume=1.0`（全零 PCM 仍静音）并监听中断/媒体服务重置自愈，刷新键仅作兜底。
> ② **封面占位**：iTunes 搜不到时新增网易云搜索→歌曲详情→专辑封面第二兜底（《最佳位置》实测 iTunes 返回 0 条、网易云可命中）；`makeState` 预算先为封面预留 700B；封面后到以「曲目+字节指纹」去重补推。
> ③ **灵动岛文字**：紧凑态左侧从 7 字/96pt（超出可用宽度会被裁空）改为 3 字步进窗/44pt，极简态叠 2 字歌词；Live Activity `relevanceScore` 提到 100，避免与 Apple Music 自身活动并存时被压成只露封面。
> ④ **负一屏 / 桌面小组件（新 target `MusicIslandTodayWidget`）**：systemSmall / systemMedium / accessoryRectangular；显示封面、歌名/歌手、当前句大字、下一句淡字、进度条；无歌词「暂无歌词」；点击 `musicisland://today` 拉起 App。App 把快照（含后续 48 句绝对切换时刻）写 App Group 并 15s/按行节流 `reloadTimelines`；时间与进度用系统 timer 视图，歌词行由 TimelineProvider 预排 entry。
> ⑤ **冷启动首帧整页尺寸异常**：根因是 `WhiteGlassBackdrop` 作为 ZStack 子视图参与布局，异步封面到达时全屏模糊图把 ZStack 撑宽、内容整体溢出被裁；现改为 `.background` 修饰器（不参与布局）+ 外层 `.clipped()`，并为进度宽度/时间/ContentState 进度加 NaN/Infinity 守卫。
> ⑥ **锁屏只专注歌词**：去掉锁屏卡里与 Apple Music 重复的封面/歌名/歌手，只保留 上一句（淡）/ 当前句（大字）/ 下一句（淡）；底部极细进度线 + 弱化时间 + 右下角小刷新键；不再设固定 `minHeight`，改自适应高度 + 底部实内边距，修复时间被卡片下圆角裁切。
> ⑦ **繁简转换补全**：内置映射补入 OpenCC `TSCharacters` 缺失的 61 组差异字（開→开、戰→战、線→线、買→买、願→愿、餘→余、麵→面、麼→么等），并对「著」按歌词语境转「着」（對著/想著/說著→对着/想着/说着），同时保留「著名/著作/顯著」等词。
> ⑧ **打磨（12-21）**：灵动岛受限宽度适配（iOS 27 `isDynamicIslandLimitedInWidth`，双活动并存时压字数/封面尺寸；该环境键仅存在于 iOS 27 SDK，用自定义编译条件 `MUSICISLAND_IOS27_SDK` 门控——当前 CI 为 iOS 26.5 SDK，该适配未编入，以固定 3 字/44pt 紧凑窗运行，已防「只有封面没歌词」；待 iOS 27 SDK 构建并定义该条件后启用）；锁屏卡深色模式优雅降级（深底白字玻璃变体，次字白 72%）；锁屏动态字体（UIFontMetrics，上限 1.6×）；首次启动引导与权限说明（设置页可重看）；清缓存二次确认。
> ⑨ **校验**：`tools/check_project.py` 增加 TodayWidget target、三份 entitlements、两个 appex 嵌入、v1.7 源码契约（26 项）与锚点/行切换数学模拟；CI 组装 IPA 时同时校验两个 `.appex`。
> 需求基线见 `docs/REQUIREMENTS-v1.7.md`，执行规则见 `docs/RULES.md`，回归清单见 `docs/REGRESSION.md`，调研见 `docs/RESEARCH.md`。

> **v1.6 完整体（build 6）追加**：④ **玻璃质感升级**：CI 切到 `macos-26`（Xcode 26 / iOS 26 SDK）；主界面铺全屏「当前专辑封面取色重度模糊光晕」背景（`WhiteGlassBackdrop(artworkData:)`），底部胶囊与信息卡使用原生 Liquid Glass（`.glassEffect(.regular.tint(...).interactive(), in:)`，iPhone iOS 27.3 生效）；旧系统回退 Material + 镜面高光 + 1px 渐变描边 + 内阴影；锁屏卡加封面取色 tint、顶部镜面高光、双层渐变折射描边。⑤ **App 图标 v2**：白玻璃 + 黑曜石灵动岛内 7 根声波柱 + 细蓝进度胶囊，无文字；由 `tools/generate_icon.py` 在 CI 现画。⑥ **偏移校准**：每首歌 ±0.5s（±5s 封顶）持久化（键 = 归一化 `歌名|歌手`），App 歌词区与设置页均可调，只改歌词偏移不改播放锚点；**繁简转换**开关默认开启（内置 4118 对轻量映射，App / 锁屏 / 灵动岛 / 车载一致）；⑦ **动效与触感**：歌词换行 spring 缩放/透明度过渡、`contentTransition(.numericText())`、进度条渐变柔光、`sensoryFeedback`、诊断折叠进 DisclosureGroup、无障碍标签。


> **v1.6 修复（build 6，最高优先级，覆盖下文旧说明）**：① **后台进度冻结（P0）**：v1.5 真机显示前台 `currentPlaybackTime=209.2` 正确，但锁屏卡停在 `2:13`（Apple Music `3:05`）。原因是 App 切后台后 `currentPlaybackTime` 会冻在最后一次前台读数，而旧冻结检测用的连续性锚点又被冻结值每 0.5s 覆盖、MediaRemote 只在公开源不可用时才查。现在：原始读数不变但墙钟在走 → 用连续性锚点补间、绝不拿冻结值重锚；MediaRemote 无论公开源是否可用都每秒轮询一次（后台进度与播放/暂停状态的权威源）；`isPlaying` 综合 MediaRemote rate、原始读数是否推进、`playbackState`；诊断页显示 `[冻结]`、`状态=`、`playing=`、`MR=`。② **歌词多源聚合**：LRCLIB（繁简折叠 + 清洗版本后缀 + 多查询变体 + 分档时长容差 + 统一打分）→ 网易云音乐（含 `tlyric` 译文）→ QQ 音乐 → 酷狗（仅 LRC，KRC 跳过），均静默降级；`tools` 实测常见 90 首华语歌 LRCLIB 命中率由 76/90 提升到 85/90，未中由网易云补齐。③ **手动兜底**：设置页「搜索歌词（多源）」可改歌名/歌手搜候选（来源/时长/首句预览），点选即按歌名+歌手持久化绑定、自动匹配不再覆盖；新增「从文件导入 .lrc」；无歌词时锁屏/灵动岛显示歌名+「暂无歌词」，App 内给出搜索/导入/粘贴引导。详见 `docs/PROGRESS-SYNC-FIX.md` §v1.6 与 `docs/LYRICS-MULTISOURCE.md`。

> **v1.5 修复（build 5，覆盖下文 v1.4 / v1.3 段落）**：真机回归修复两项——① **进度不同步（P0）**：`MPMusicPlayerController.currentPlaybackTime` 在 iOS 26/27 返回 0，`NowPlayingMonitor` 改为四源进度解析（player → MediaRemote 弱链接 → nowPlayingInfo → 持久化的连续性锚点），锁屏 / 灵动岛 / 主界面 / 车载共用同一 `anchorElapsed + anchorDate`；刷新键先取最新快照再重锚。② **锁屏封面占位（P1）**：4KB 守卫调为 3800B 且优先保内嵌封面（多档候选图），封面来源四路兜底（nowPlayingItem → nowPlayingInfo → MediaRemote → iTunes Search）。设置页新增「播放进度诊断」。详见 `docs/PROGRESS-SYNC-FIX.md`，本机算法模拟 `python3 tools/simulate_sync.py`。

> **v1.4 当前裁决（覆盖下文 v1.3 段落）**：全 App 只保留唯一主题「苹果白色玻璃」（`whiteGlass`，明亮通透的 Liquid Glass；玻璃仅用于底部浮动胶囊栏与锁屏卡片，主体内容落在浅色光晕底上）。`cine` 胶片沙龙 / `glass` 液态玻璃 / 更早的 `felt`、`mono` 全部下线，旧偏好值安全回退到 `whiteGlass`。App 新增 1024×1024 图标（`tools/generate_icon.py` 纯 Python 生成，CI 打包前现画）。
> 灵动岛：长按展开为「上句淡 / 当前句亮 / 下句淡 + 三键播放控制（Button(intent:) + LiveActivityIntent）」；紧凑态「左：当前句步进窗口 + 右：封面」；极简态「封面圆片 + 进度环」。锁屏卡：三行歌词 + 进度 + 刷新键（重载歌词并重锚）。
> 功能修复：歌词不同步（windowIndex 以距锚点秒数比较 + 48 行窗口 + push 用最新快照外推锚点）、锁屏/岛内不显示歌词（空行跳过 + 窗口首行=当前行-1）、三处进度一致（TrackSnapshot.capturedAt / playbackElapsed）、锁屏封面（ContentState 内嵌 artworkData）。build 3。
> 下文「两套视觉风格（v1.3）」等旧描述仅作历史记录。

# MusicIsland（v1.3）

读取 Apple Music 当前播放的歌曲，自动从 LRCLIB 匹配逐行歌词，并以 Live Activity（灵动岛 + 锁屏）常驻展示单行滚动的当前句。

## 1. 环境要求

- macOS，Xcode 15 或更高版本；
- iOS 17.0 及以上**真机**（灵动岛需 iPhone 14 Pro 及以上机型；模拟器无法展示灵动岛，只能查看锁屏卡片）；
- 零第三方依赖，无需安装 CocoaPods 或 Swift Package；
- 工程附带 `project.yml`（XcodeGen 描述，与 `project.pbxproj` 等价）：安装 XcodeGen 后在工程根目录执行 `xcodegen generate` 可重建 `.xcodeproj`。

## 2. 工程结构与 Target 说明

```
MusicIsland/
├── MusicIsland.xcodeproj/
│   ├── project.pbxproj
│   └── xcshareddata/xcschemes/MusicIsland.xcscheme   ← 共享 scheme（CI 命令行构建用）
├── .github/workflows/build.yml                        ← GitHub Actions 云端出包（未签名 IPA）
├── project.yml
├── README.md
├── docs/
│   ├── SPEC.md
│   ├── INSTALL-WITHOUT-MAC.md                          ← 无 Mac 出包 + 手机自签安装指南
│   └── screenshots/                                     ← 两套风格对比图与单风格截图
├── tools/
│   ├── check_project.py                                 ← 工程静态自检
│   └── render_style_previews.py                         ← 风格截图渲染脚本
├── Shared/                                  ← 同时编译进两个 target
│   ├── LyricModels.swift
│   ├── LyricsActivityAttributes.swift
│   └── IslandTheme.swift
├── MusicIsland/                             ← 主 App target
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
└── MusicIslandLiveActivity/                 ← Widget Extension target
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

- **MusicIsland**（`com.apple.product-type.application`，Bundle ID `com.lorence.musicisland`）：主 App，负责读取系统音乐、请求与解析歌词、协调并推送 Live Activity，封面写入 App Group 容器。
- **MusicIslandLiveActivity**（`com.apple.product-type.app-extension`，Bundle ID `com.lorence.musicisland.LiveActivity`）：WidgetKit 扩展，渲染灵动岛展开态 / 紧凑态三块 / 极简态与锁屏卡片。该目标开启 `SKIP_INSTALL` 与 `APPLICATION_EXTENSION_API_ONLY`，运行时只从 App Group 读封面与状态，不发起网络请求。
- **Shared**：三个契约文件（数据模型、Activity 属性、风格与常量）同时编入两个 target，保证主 App 预览与 Widget 实际渲染同源。
- **嵌入关系**：主 App 通过 Target Dependency 依赖 Widget Extension（扩展先构建），再由主 App 的 `Embed Foundation Extensions` 构建阶段（`dstSubfolderSpec = 13`）把 `.appex` 拷入 App 包。

## 3. 签名与 App Group 修改步骤

1. **更换开发团队**：在 Xcode 的 Signing & Capabilities 中，把两个 target 的 Team 选为自己的开发团队（工程内 `DEVELOPMENT_TEAM` 留空、`CODE_SIGN_STYLE = Automatic`，首次运行自动生成描述文件）。
2. **核对 Bundle ID 与 App Group**：若更换 Bundle ID，需同步修改两个 target 的 `PRODUCT_BUNDLE_IDENTIFIER`；若更换 App Group 名称，必须同时修改两份 `.entitlements` 与 `Shared/IslandTheme.swift` 中的 `defaultAppGroupID`（运行时解析的兜底值，见下注），三者保持一致。
3. **后台登记能力**：在 Apple Developer 后台为对应 Bundle ID 开通 App Groups 能力，并登记与上一步一致的 group id。

> 运行时解析：实际使用的 App Group id 优先读本 bundle Info.plist 的 `MusicIslandAppGroup`，其次读自签工具写入的 `ALTAppGroups.first`，最后回落到 `Shared/IslandTheme.swift` 的 `defaultAppGroupID`（默认 `group.com.lorence.musicisland`）。

## 4. 运行与验证灵动岛歌词

1. 真机连接电脑，选择 `MusicIsland` scheme，点击 Run 安装到手机。
2. **先打开系统 Apple Music，播放一首歌曲**。必须先在 Apple Music 里开始播放，主 App 才能读到正在播放的曲目、进度与封面。
3. 回到 MusicIsland 主界面，点击「开启灵动岛歌词」（未播放时按钮为禁用状态）。
4. 回到桌面查看灵动岛：展开态显示封面、歌名、单行滚动的当前句、下一句与进度条；紧凑态分别展示封面与进度环、极简波形。锁屏可查看更宽的歌词卡片。
5. 验证更新：切歌、暂停 / 恢复播放、拖动进度条，观察灵动岛与锁屏内容随之刷新；切换风格画廊中的主题，当前活动应立即换肤。
6. 模拟器注意：灵动岛在模拟器上不可用，紧凑态与展开态请在真机观察；锁屏卡片样式可在模拟器预览。

## 5. 已知限制

- **刷新频率受系统限额**：Live Activity 不支持每秒推送。主 App 仅在切歌、暂停 / 恢复、拖动进度、歌词滑动窗口将用尽、主题变化时推送；系统在资源紧张时可能降频更新，或结束长时间未活动的条目。
- **仅支持系统音乐 App**：只能读取 Apple Music（系统音乐 App）的正在播放信息，无法读取 Spotify、网易云音乐等第三方播放器。
- **后台保活为实验性方案**：通过静音音频与 `playback` 类别（`mixWithOthers`）维持后台存活，用于持续同步歌词；该方案存在 App Store 审核被拒的风险，可在设置页关闭保活开关。
- **歌词覆盖率依赖 LRCLIB**：歌词来自 LRCLIB 公开曲库，冷门歌曲、翻唱曲目、部分外文歌可能没有同步歌词；纯音乐曲目显示「纯音乐 · 无歌词」。也可在设置页手动粘贴 LRC 文本覆盖当前歌缓存。
- **模拟器限制**：模拟器不支持灵动岛，只能观察锁屏卡片；灵动岛各区域的实际效果以真机为准。
- **App 图标**：由 `tools/generate_icon.py` 在 CI 现画 1024×1024（白玻璃+黑曜石灵动岛+7 根声波柱+细蓝进度胶囊，无文字），仓库不存二进制 PNG；本地预览见 `docs/screenshots/icon-1024.png`。

## 6. 两套视觉风格（v1.3）

所有区域从 `IslandStyles.palette(theme)` 取色，风格差异只体现在背景、字体与装饰层，主 App 画廊预览与 Widget 渲染同源：

| 风格 | 背景 | 字体 | 专属装饰 |
|---|---|---|---|
| 胶片沙龙 `cine`（默认） | 暖褐到近黑竖向渐变 | 衬线体 | 上下遮幅线、四角暗角、琥珀色内描边 |
| 液态玻璃 `glass` | 冷调深蓝渐变 + 左上高光斑 | SF 无衬线，字距收紧 | 顶部渐变描边、内层高光线、玻璃反光斜条 |

> v1.3 起只保留以上两套；原「毛毡布艺 felt」「极简黑白 mono」已按裁决下线。若设备上曾选中过这两套，启动时会自动回退并写回默认的胶片沙龙，不需要手动清数据。

## 7. 故障排查

| 现象 | 排查方向 |
|---|---|
| 编译报签名 / Provisioning 错误 | 两个 target 均换成自己的开发团队并保持自动签名；确认 Bundle ID 未被其他账号占用；检查 entitlements 中的 App Group 已在开发者后台登记 |
| 灵动岛始终不出现 | 确认真机为 iOS 17 及以上且机型支持灵动岛；系统设置中允许该 App 的 Live Activity；先在 Apple Music 开始播放，再回到 App 点击开启 |
| 歌词空白或提示未匹配 | 检查网络连接；LRCLIB 曲库可能没有该曲目；可在设置页手动粘贴 LRC 覆盖当前歌缓存 |
| 后台一段时间后停止更新 | 受系统刷新限额影响，或保活被系统中止；确认设置页保活开关已打开；第三方播放器不在支持范围内 |
| 封面不显示 | 封面写入 App Group 失败时会退化为强调色块加音符图标；核对两个 target 的 entitlements 与 App Group 一致，确认 App Group 容器可读写 |
| Widget 编译报 API 不可用 | Widget 目标为 `APPLICATION_EXTENSION_API_ONLY`，不能调用仅主 App 可用的 API；共享逻辑放入 `Shared/` |
| 风格切换后灵动岛未换肤 | 确认当前存在进行中的 Live Activity；主题写入 App Group UserDefaults 后会立即更新活动，若仍未生效可关闭后重新开启 |

## 8. 没有 Mac：GitHub Actions 云端出包 + 手机安装

手边没有电脑时，可由仓库自带的 GitHub Actions 工作流在 macOS runner 上编译出**未签名 IPA**，再用手机端签名工具重签安装：

1. 把仓库上传到自己的 GitHub 账号，在 Actions 页面运行 **Build unsigned IPA**（可选填入自定义 Bundle ID）；
2. 等待 5–10 分钟，从 Release 页面或 Artifact 下载 `MusicIsland-unsigned.ipa`，存到「文件」；
3. 在 Feather / ESign / SideStore 等签名工具中以本人 Apple ID 或证书重签，信任描述文件后安装。

> 仓库已配置为每次 push 到 `main` 自动触发 **Build unsigned IPA**；构建出的未签名 IPA 会发布为
> Release 附件（tag 形如 `build-<run_number>`），同时作为 Artifact 保留 30 天。

完整步骤、三条路线对比与自签注意事项见 **[docs/INSTALL-WITHOUT-MAC.md](docs/INSTALL-WITHOUT-MAC.md)**。

## 9. 自签能力限制速查表

| 能力 | 免费 Apple ID 自签 | 付费开发者账号 |
|---|---|---|
| Live Activity / 灵动岛 | 可用，前提是签名工具把主 App 与 Widget 扩展一起重签；不处理扩展则灵动岛与锁屏卡片都不出现 | 可用 |
| App Group（封面、主题共享） | 官方能力表对免费账号开放，但 SideStore / AltStore 会改名为 `group.<id>.<TeamID>` 并写入 `ALTAppGroups`；工程已按该键优先解析，Widget 能否读到取决于扩展是否也写入了同样的键 | 可在后台正常注册 group（group 名全局唯一，可能需要改名） |
| 封面图片 | 若被剥离 App Groups entitlement，仅封面受影响：封面退化为强调色块 + 音符（ArtworkThumb fallback）；歌词 / 主题切换 / 滚动 / 灵动岛均正常（随 ContentState 下发），不崩溃 | 正常 |
| 后台保活（`audio` 后台模式） | 官方能力表对免费账号开放，可用；受签名有效期约束 | 可用 |
| 签名有效期 | 7 天，到期需在签名工具续签 | 证书 1 年；可走 TestFlight |
| 同时自签数量 | 每台设备最多 3 个 | 按账号额度 |
| 分发范围 | 仅本人设备 | 可 TestFlight 分发测试成员 |
