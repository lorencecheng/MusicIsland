# MusicIsland v1.7 针对性技术调研（RESEARCH）

- 调研日期：2026-12-20；适用版本：v1.7（iOS 17+，目标机型 iOS 27.3 / iPhone 18 Pro 类）。
- 范围：Live Activity 灵动岛与锁屏呈现、字级歌词能力、翻译管线、竞品功能清单与跨端封装示例。
- 约束：本轮只做调研与文档，不改任何源码、不推送 GitHub；所有 URL 均为本轮实际打开或搜索结果中出现的真实链接，打不开或搜不到的条目已在第四节标注「未核实」。
- 工程现状对照（已读源码，未改动）：`MusicIslandLiveActivity/LyricsLiveActivity.swift`（四区域组装）、`IslandCompactViews.swift`（紧凑左 3 字步进窗 / 右 26pt 封面 / minimal 29pt 圆环）、`LyricTimeline.swift`（步进窗算法）、`Shared/LyricsActivityAttributes.swift`（4KB 内容窗口）、`MusicIsland/LiveActivityController.swift`（relevanceScore 100、staleDate）、`MusicIsland/LyricsCoordinator.swift`（推送节奏与译文合并）、`Shared/LyricModels.swift`（LyricLine 仅行级 time/text）、`MusicIsland/LRCParser.swift`（剔除字级 `<mm:ss.xx>` 标签）、`MusicIsland/LRCLIBClient.swift`（LRCLIB→网易云→QQ→酷狗，KRC 跳过）、`MusicIslandWidget/MusicIslandWidget.swift`（桌面/负一屏小组件）。

## 一、结论摘要（本轮采纳）

1. 灵动岛四区域分工与官方示例一致：compactLeading 放主信息、compactTrailing 放辅助信息（图标/时间/封面）、minimal 只留最关键标识、expanded 用 center/leading/trailing/bottom 排布；现状 `LyricsLiveActivity.swift` 的结构不需要推翻。
2. 双 Live Activity 并存是系统级行为：iPhone 18 Pro 可同时上两个活动（各自缩窄宽度的 compact 前后导），其他机型两个都进 minimal，一个 attached 一个 detached；`relevanceScore` 只决定本 App 自身多个活动的排序与锁屏顺序，跨 App 谁占 compact 位由系统决定，这一点不能靠调高评分保证。
3. 时间与进度继续走系统驱动的 `Text(timerInterval:countsDown:)` 与 `ProgressView(timerInterval:countsDown:)`，Widget 侧无需为倒计时重载时间轴；现状该路线正确，保留。
4. 字级（逐字卡拉 OK）高亮本轮不接入：现有歌词源只到行级时间戳，模型与解析器都不承载字级节点；接入需要扩模型、改四源抓取与解密、重估 4KB 窗口预算，列为后续单源 PoC 选项。
5. 翻译维持「源站自带译文优先，主 App 译好后随 ContentState 下发」的现状；在线机翻兜底若后续引入，应做多端点分级 + 冷却 + 缓存，Widget 扩展本身不发起网络请求。
6. 跨 App 悬浮歌词（PiP 浮窗）本轮不做：iOS 沙盒不允许第三方绘制全局悬浮窗，PiP 路线与后台音频会话争抢且易被挂起，结论与既有 `docs/CARPLAY-AND-TRANSLATION.md` 一致。
7. 竞品功能中值得借鉴的是：桌面/StandBy 小组件（已做）、译文对照（部分已做）、歌词分享卡（App 内小功能，低优先级）；不做的是：全局悬浮窗、Shazam 式麦克风识歌、Spotify Web API 登录取词、Apple Watch 活动。

## 二、调研明细

### A. Apple 官方文档与示例

**来源**：https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities （中文镜像 https://developer.apple.com/cn/documentation/activitykit/displaying-live-data-with-live-activities ）
｜ **学到什么**：单活动时系统用 compact 呈现，由前导侧与后随侧两个独立视图组成；多活动并存时可见数量取决于机型，文档明确点名「iPhone 18 Pro 在灵动岛同时显示两个 Live Activity，每个可见活动使用缩窄宽度的 compact leading/trailing；其他机型两个活动都以 minimal 呈现，一个与灵动岛相连（attached），另一个分离（detached）」。minimal 也会出现在 StandBy 顶部。活动最长活跃 8 小时，结束后锁屏最多再残留 4 小时（合计 12 小时）；单次更新内容不得超过 4KB。
｜ **是否采纳**：采纳为设计依据。
｜ **对应改动/文件或原因**：现状 `IslandCompactViews.swift` 已按 compact 左词右封面、minimal 圆环+2 字窗实现；需补一条真机回归项：在双活动并存的缩窄场景下核对 leading/trailing/minimal 三套视图是否被裁切。

**来源**：https://developer.apple.com/documentation/widgetkit/displaying-dynamic-dates （中文镜像 https://developer.apple.com/cn/documentation/widgetkit/displaying-dynamic-dates/ ）
｜ **学到什么**：无需重载小组件即可自动走动的倒计时用 `Text(timerInterval:countsDown:)`；进度走向未来日期用 `ProgressView(timerInterval:countsDown:)`，进度条在日期区间内随时间自动填充。
｜ **是否采纳**：采纳，现状已用。
｜ **对应改动/文件或原因**：`MusicIslandWidget.swift` 与锁屏/岛内时间进度均走系统 timer 视图；保持该路线，不要回退到 TimelineView 每秒重算倒计时。

**来源**：https://developer.apple.com/documentation/swiftui/text/init(timerinterval:pausetime:countsdown:showshours:).md ；https://developer.apple.com/tutorials/data/documentation/swiftui/progressview/init(timerinterval:countsdown:).md
｜ **学到什么**：两个初始化器均为 iOS 16+ 提供；`Text` 在 widget 内会因内容持续变化而横向弹性扩展填充可用宽度；`ProgressView` 默认随时间清空（countsDown=true），填充实排传 false。
｜ **是否采纳**：采纳为 API 事实核对。
｜ **对应改动/文件或原因**：岛内紧凑位宽度极窄，若用 timer 文本需限定宽度与字号，避免把另一侧挤掉；现状紧凑态未放倒计时文本，符合该约束。

**来源**：https://developer.apple.com/documentation/swiftui/food-truck-building-a-swiftui-multiplatform-app （示例仓库 https://github.com/apple/sample-food-truck ）
｜ **学到什么**：官方 Food Truck 示例的 DynamicIsland 写法：expanded 用 `DynamicIslandExpandedRegion(.leading)` / `.trailing`（trailing 带 `priority: 1` 与 `.dynamicIsland(verticalPlacement: .belowIfTooWide)`）；compactLeading 放图标；compactTrailing 放 `Text(timerInterval:context.state.timerRange, countsDown: true)` 并 `.monospacedDigit()`、限宽 40；minimal 放图标；并用 `contentMargins(_:for:)` 分别给 expanded / compactLeading / minimal 设边距。计时区间 `timerRange: Date.now...future` 存在 ContentState 里。
｜ **是否采纳**：采纳格局参考。
｜ **对应改动/文件或原因**：对照 `LyricsLiveActivity.swift`：leading=岛头、trailing=时钟、bottom=三行歌词+控制键、compactLeading=步进窗、compactTrailing=封面、minimal=圆环，分工与示例一致；可借鉴示例的 `contentMargins` 分区边距与 trailing 限宽写法，避免长文本在缩窄时挤压封面。

**来源**：https://developer.apple.com/videos/play/wwdc2026/223/ （中文镜像 https://developer.apple.com/cn/videos/play/wwdc2026/223/ ）
｜ **学到什么**：WWDC26《Live Activities essentials》明确：compactLeading / compactTrailing / minimal 是用户未主动交互时显示的小视图，应只放必要信息；minimal 视图应提供用户快速查看所需的最重要信息（示例为剩余时间圆形表盘）。
｜ **是否采纳**：采纳为 minimal 取舍依据。
｜ **对应改动/文件或原因**：见第三节「极简态」评估——minimal 的主体应是封面+进度环，叠加歌词属于锦上添花，不能喧宾夺主。

**来源**：https://developer.apple.com/documentation/swiftui/environmentvalues/isdynamicislandlimitedinwidth
｜ **学到什么**：系统在横屏、iPhone Duo、或 iPhone 18 Pro 上有两个及以上活动时，会以有限宽度渲染 compact/minimal；提供 `isDynamicIslandLimitedInWidth` 环境值供视图按缩窄宽度自适应（示例：缩窄时显示缩写「Ltd」，否则显示全文）。
｜ **是否采纳**：建议采纳。
｜ **对应改动/文件或原因**：现状 `IslandCompactLeading` 固定 3 字/44pt、`IslandCompactTrailing` 固定 26pt 封面；可在缩窄环境值下把 leading 压到 2 字或音符符号、trailing 封面缩到 22pt，避免双活动并排时被系统裁空。

**来源**：https://developer.apple.com/design/human-interface-guidelines/live-activities/ ；https://developer.apple.com/documentation/WidgetKit/DynamicIsland
｜ **学到什么**：HIG 列出 Live Activity 在 iPhone/iPad 锁屏、主屏幕、灵动岛、StandBy，Mac 菜单栏，Apple Watch 智能堆栈，CarPlay 仪表盘的呈现位置；`DynamicIsland` 初始化器接收 expanded / compactLeading / compactTrailing / minimal 四个闭包。
｜ **是否采纳**：采纳为位置清单核对。
｜ **对应改动/文件或原因**：StandBy 无需单独开发，系统会把锁屏活动或 minimal 投到待机；本工程展示位为锁屏 + 灵动岛 + 桌面/负一屏小组件，与公开能力一致。

### B. 开源参考项目

**来源**：https://yudaotor.github.io/lyrimuse/zh/ ；仓库 https://github.com/Yudaotor/lyrimuse ；字级格式解析源码 `lyrimuse-engine/lyricswordformat.go`（已通过 GitHub 连接器读取文件内容）
｜ **学到什么**：Lyrimuse 是 macOS 开源桌面歌词（SwiftPM 客户端 + Go 引擎，macOS 14+），支持 Apple Music、Spotify、QQ 音乐、网易云、酷狗、酷我、汽水、YouTube Music、KKBOX、Amazon Music 等 25 款播放器；歌词源 16 路统一打分选最优，支持译文、日语罗马音/假名、粤语读音，展示位含桌面悬浮歌词、刘海下灵动岛胶囊、菜单栏、触控栏、歌词窗口；另有 Last.fm 记录与 Discord 状态。字级格式方面，引擎内部缓存统一为 YRC 语法，兼容 YRC / TTML / QRC / KRC / enhanced-LRC 五种文件格式：YRC 行头 `[start,dur]`、词条 `(start,dur,idx)文本`；KRC 词条为相对行始偏移（允许负数）`<offset,dur,0>文本`，文件头 `krc1`，正文 zlib 压缩后异或；QRC 为 XML 外壳，正文 zlib 压缩 → 补零到 8 的倍数 → 3DES → 11 字节头 → qmc1 位置异或。译文/罗马音按「文字相同 + 时间戳容差（100ms 内同戳、700ms 内就近）」挂回逐字行。
｜ **是否采纳**：部分采纳：打分聚合思路与译文/读音挂行思路可参考；字级格式解密本轮不落地。
｜ **对应改动/文件或原因**：对照 `LRCLIBClient.swift`（四源接力、KRC 跳过）与 `LRCParser.swift`（字级标签剔除）：若后续做字级，可复用其「内部统一一种语法、外部格式互相转换」的模型设计；当前 `LyricLine` 只有 time/text，需先扩字级节点结构。Lyrimuse 客户端 Swift 层的岛形渲染细节未逐文件打开，见第四节未核实项。

**来源**：https://github.com/ateymoori/lyricglow （README 已通过 GitHub 连接器读取；CHANGELOG 见仓库内 `CHANGELOG.md`）
｜ **学到什么**：LyricGlow 是 macOS 11+ 的 Electron + TypeScript 菜单栏歌词（LSUIElement 无 Dock 图标），支持 Spotify 与 Apple Music（AppleScript 本地探测），三行视图（上/当前/下）、全文弹窗点击跳转、菜单栏当前句、桌面悬浮歌词（点击穿透、悬于全屏 App 之上，可拖动/锁定）。歌词源为 LRCLIB（仅同步 LRC），艺人元数据来自 TheAudioDB，可选 Spotify Web API；翻译走 Google Translate 网页端点主用、Lingva Translate 自动兜底，覆盖 43 语言含阿拉伯语/波斯语/希伯来语 RTL；歌词、封面、译文磁盘缓存默认 7 天。轮询自适应：播放中 1.8s、暂停 3s、空闲 5s，传输动作后立即补轮一次；渲染层在轮询区间内插值推进进度与词 glow，暂停时停止渲染，菜单栏句按下一行到期时刻调度更新。
｜ **是否采纳**：管线思路部分采纳，形态不照搬。
｜ **对应改动/文件或原因**：翻译兜底分级（主端点 → 备用端点 → 冷却静默）可借鉴；其字级 glow 依赖的数据来源未核实（LRCLIB 为行级，推测为行内插值，见第四节）。桌面悬浮歌词属 macOS 权限模型，不移植到 iOS。

**来源**：https://docs.lyricify.app/lyrics/guide/
｜ **学到什么**：Lyricify 文档对歌词格式的标准说明：LRC 仅逐行；QRC 记录每个字/词的起始时间与时长，写法 `[start,duration]Word(start,duration)word`；YRC 为网易云逐字格式；另有 Lyricify Syllable 与 Apple Syllable（音节级、含演唱者/背景人声信息）。
｜ **是否采纳**：采纳为格式事实参考。
｜ **对应改动/文件或原因**：用于评估字级接入成本；本工程当前解析口径与 LRC 一致，未触达 QRC/YRC 节点结构。

### C. 跨端封装示例

**来源**：https://github.com/NoobDigital/react-native-dynamic-island （iOS 侧文件 `ios-widget/DynamicIslandWidgetLiveActivity.swift`）；另一分发包 https://www.npmjs.com/package/react-native-dynamic-island-master （hoaphantn7604）
｜ **学到什么**：React Native 封装最终在 iOS 侧仍是一套 ActivityKit / DynamicIsland 闭包：expanded 四个 `DynamicIslandExpandedRegion`（leading/trailing/center/bottom），compactLeading 放图标，compactTrailing 放状态文本，minimal 独立视图；插件侧只暴露 hasDynamicIsland、areActivitiesEnabled 等探测与开始/更新/结束桥接。
｜ **是否采纳**：仅作结构对照。
｜ **对应改动/文件或原因**：印证本工程四区域划分无跨端差异；RN 封装的维护状态与两个仓库归属关系未评估。

**来源**：https://github.com/Cap-go/capacitor-live-activities ；文档 https://capgo.app/id/plugins/capacitor-live-activities/ ；npm https://www.npmjs.com/package/capacitor-live-activities
｜ **学到什么**：Capacitor 插件用 JSON 模板描述锁屏与灵动岛布局，内置倒计时/相对时间显示、进度条、SF Symbols、图片与渐变；iOS 侧仍要求自建 Widget Extension、开启 Include Live Activity、嵌入主 App、配置 `NSSupportsLiveActivities`，不实现 App Intents / Siri / Spotlight 队列。
｜ **是否采纳**：仅作对照。
｜ **对应改动/文件或原因**：说明跨端框架不降低 ActivityKit 侧的原生配置要求；本工程为原生 SwiftUI，无需引入该类封装。

### D. 商业竞品（App Store 页面文案，功能清单以页面为准）

**来源**：https://apps.apple.com/cn/app/id6476125287 （灵动歌词）
｜ **学到什么**：页面列功能：锁屏歌词 + 灵动岛歌词、主屏幕小组件与 StandBy 歌词、悬浮窗歌词、歌词翻译（任意语言）、Apple Music 与 Spotify 双支持、识歌模式（识别其他 App/网页及环境播放的音乐并取词）、精美歌词分享卡片；免费 + 会员订阅。
｜ **是否采纳**：逐项评估见第三节。
｜ **对应改动/文件或原因**：对照现状：锁屏/灵动岛/小组件已有；翻译仅有源站译文；悬浮窗、识歌、Spotify、分享卡未做。

**来源**：https://apps.apple.com/cn/app/id6762172738 （灵动歌词 2.0：多载体-浮动歌词）
｜ **学到什么**：多载体覆盖：歌词岛、锁屏、桌面小组件、悬浮窗、车载屏幕、Apple Watch、StandBy；翻译、识歌、歌词分享、主题样式；Premium 解锁无广告、更多主题、完整翻译、无水印分享。
｜ **是否采纳**：部分参考。
｜ **对应改动/文件或原因**：Apple Watch 活动与车载原生界面属额外平台能力，本轮不做；主题样式本工程已收敛为单一 whiteGlass 主题。

**来源**：https://apps.apple.com/hk/app/id6753217999 （灵动歌词：卡拉OK 小组件）
｜ **学到什么**：支持 iPhone、锁屏、小组件、StandBy、Dynamic Island、Apple CarPlay；Apple Music 与 Spotify；内建歌曲辨识；30 种以上语言即时翻译；浮动歌词；免费试用 + 订阅。
｜ **是否采纳**：部分参考。
｜ **对应改动/文件或原因**：CarPlay 原生界面受 entitlement 限制（详见 `docs/CARPLAY-AND-TRANSLATION.md`），本工程保持无 entitlement 路线。

## 三、对当前 v1.7 的具体建议

### 1. 极简态（minimal）：封面 + 2 字歌词 + 进度环是否足够

- 官方口径（WWDC26 223，可验证）：minimal 是多活动并存或空间受限时的兜底，应只放最重要信息。现状 `IslandMinimal` 为 29pt 圆片：内嵌封面叠 38% 黑遮罩、居中 2 字白色粗体歌词（10.5pt，黑色阴影）、外圈 22% 白环 + 强调蓝进度环。
- 风险：29pt 直径内同时放封面、2 字文本、双层环，字与环互相压盖；detached minimal（右侧独立圆点）场景下可读性更差。
- 建议：minimal 主体保留封面圆片 + 进度环；2 字歌词作为可选叠加（可设置开关），字号与阴影在真机复核；优先保证圆环与封面不被文字遮挡。不要在 minimal 塞译文或第三行信息。

### 2. 紧凑态：左侧 3 字步进窗 + 右侧封面策略

- 现状 `IslandCompactLeading`：TimelineView 0.5s 周期，`compactSnippet(maxChars: 3)`，限宽 44pt、尾截断、最小缩放 0.72；`IslandCompactTrailing`：26pt 封面圆角 8。
- 建议：引入 `isDynamicIslandLimitedInWidth` 环境值做两档：非缩窄维持 3 字 + 26pt 封面；缩窄时 leading 退到 2 字或音符符号、trailing 封面 22pt。步进相位仍按行起始时刻本地推导（`LyricTimeline.compactSnippet` 的 0.9s/字算法保留），不依赖 App 每秒推送。
- 注意：紧凑态宽度由系统决定，文案必须单行、可截断；不要在 trailing 放时长文本（Food Truck 示例的 trailing 限宽 40 是时间数字，本工程 trailing 为封面，无需计时文本）。

### 3. 双 Live Activity 并存时的 relevance 与优先级

- Apple 可验证事实（来自官方文档）：
  - iPhone 18 Pro 可同时显示两个活动，各自缩窄宽度的 compact 前后导；其他机型两个活动都进 minimal，一 attached 一 detached。
  - `relevanceScore` 用于在「本 App 自己启动的多个活动」之间决定谁上灵动岛、以及锁屏上的排序：未设分或同分则先启动者上岛，分高者上岛；官方示例重要内容给 100、次要给 50。
  - 文档未提供跨 App 评分规则；与 Apple Music 自身活动并存时谁占 compact 位，属系统调度。
- 工程假设（未经官方文档承诺，需真机验证）：当前 `LiveActivityController.makeContent` 把 relevanceScore 固定 100，只能在本 App 内部活动排序中占优，不能保证压过系统 Music 活动；若真机观察到岛内只剩 Apple Music 封面/波形，可能原因包括：系统把本活动降到 minimal 或 detached、本活动内容窗口为空/未通过 4KB 校验、活动被系统判定 stale、或设备本身只允许一个 compact 位。
- 建议：保留 100 分与 staleDate 策略；补真机回归项：双活动并排时截图核对 compact/minimal 两套布局；不要把「调高 relevance 分数」当作解决上岛竞争的手段。

### 4. 逐字高亮是否值得接入

- 现状核实：`LyricLine` 仅 `time` + `text`；`LRCParser` 主动剔除增强 LRC 的 `<mm:ss.xx>` 字级标签；四源中酷狗 KRC 加密格式直接跳过，网易云/QQ 抓取的均为 LRC 行级正文。即现有数据链路没有任何字级时间戳落地。
- 接入代价（参照 Lyrimuse 已验证实现）：模型需扩「字/词节点（起始、时长、文本）」；数据源需改抓 YRC（网易云）/ QRC（QQ）/ KRC（酷狗）并实现对应解密（QRC：zlib→3DES→qmc1 异或；KRC：zlib→异或 + krc1 头）；ContentState 4KB 预算内字级数据量显著大于行级，需重估窗口行数与封面预算。
- 建议：v1.7 不接入。后续若要做，先选单一来源（如网易云 YRC）做 PoC：验证命中率、解密稳定性、4KB 内可承载的字级窗口长度，再决定是否推广到其他源。当前行内 0.9s/字步进窗是无字级数据下的折中，保留。

### 5. 翻译兜底

- 现状：网易云 `tlyric` 逐句译文直接并入 `translations`；App 内缺译文时走 Apple Translation framework（iOS 18+）逐句翻译，当前句译文经 `ContentState.translation` 下发锁屏；Widget 扩展不发起网络请求，译文必须由主 App 译好后随状态下发。
- 建议（若后续加在线机翻兜底）：分级为「源站自带译文 → 主翻译端点 → 备用端点（参照 LyricGlow 的 Google 网页端点 + Lingva 兜底）→ 失败静默只显示原文」；坏端点加冷却时间（参照其 10 分钟冷却做法）；译文与歌词一样落本地缓存，避免每句重复翻译。语言包未就绪或不支持时静默跳过，不影响同步歌词。

### 6. 悬浮歌词（PiP 浮窗）平台限制

- 结论与 `docs/CARPLAY-AND-TRANSLATION.md` 一致：iOS 沙盒不允许第三方 App 跨应用绘制系统级悬浮窗；PiP（`AVPictureInPictureController`）理论上需把歌词渲染成 `CMSampleBuffer` 经 `AVSampleBufferDisplayLayer` 展示，并配置 long-form video 音频会话，会与 Apple Music 后台播放音频会话争抢控制权，复杂度高且极易被系统挂起。
- 建议：本轮不做；竞品页面所列悬浮窗的具体实现机制公开页面无法核实（见第四节）。现有锁屏、灵动岛、桌面/负一屏小组件已覆盖系统允许的展示位。

### 7. 竞品功能逐项裁决

| 竞品功能 | 现状 | 裁决与原因 |
|---|---|---|
| 锁屏 + 灵动岛歌词 | 已做 | 保留，继续按四区域打磨 |
| 桌面 / StandBy 小组件 | 已做（`MusicIslandWidget`） | 保留；StandBy 由系统投放，无需额外开发 |
| 译文对照 | 部分已做（源站译文 + Apple Translation） | 机翻多端点兜底列为可选，不阻塞 v1.7 |
| 全局悬浮歌词 PiP 浮窗 | 未做 | 不做，平台沙盒限制，见第 6 节 |
| Shazam 式识歌（麦克风/跨 App 取曲） | 未做 | 远期可选；需麦克风识别链路，与现有「读取正在播放」路线不同 |
| 歌词分享卡片 | 未做 | 可作为 App 内低优先级小功能（封面 + 当前句生成图片），不涉及岛/锁屏 |
| Spotify 支持 | 未做 | 不做；iOS 公开媒体源不暴露第三方播放器元数据，竞品多靠 Spotify Web API 登录换取，涉及授权与 Premium 限制 |
| Apple Watch / CarPlay 原生界面 | 未做 | 不做；CarPlay 需审批 entitlement，Watch 属额外平台；现有车载模式为 App 内横屏兜底 |
| 多主题/特效字体 | 已收敛单一 whiteGlass | 不恢复旧主题；后续若加主题走设置画廊路线 |

## 四、未核实 / 风险清单

1. Lyrimuse 客户端 Swift 层（仓库 `lyrimuse/Sources`、`lyrimuse/native`）的岛形与菜单栏渲染实现未逐文件打开；其字级格式解析、加密与缓存结构事实来自引擎文件 `lyrimuse-engine/lyricswordformat.go`（已读取），播放器与展示位清单来自其官方页面。
2. LyricGlow 的「逐词 glow」数据来源未核实：其歌词源 LRCLIB 仅提供行级 LRC，README 未说明字级时间戳从何而来；渲染层是否做行内插值，本轮未读源码确认。
3. 双活动并存的逐机型布局：官方文档仅点名 iPhone 18 Pro 双 compact、其他机型双 minimal，未逐机型列规格；非 iPhone 18 Pro 机型的实际表现需真机回归。
4. 竞品 App Store 页面描述的悬浮窗、识歌、Spotify 登录、Watch/CarPlay 等能力，其实现机制与限制条件公开页面不可核实；本报告功能清单以页面文案为准，不推断其内部实现。
5. React Native 与 Capacitor 两个跨端封装的仓库归属、维护活跃度与版本兼容性未评估；其 iOS 侧结论（仍是同一套 ActivityKit API）已核实。
6. 本调研环境为 Linux 云主机，无 Xcode 与 iOS 真机；所有灵动岛态、锁屏态表现均基于官方文档与现有源码推断，最终布局、裁切与双活动排序需在真机（含 iPhone 18 Pro 类机型）回归确认。
7. 在线翻译端点（Google 网页端点、Lingva）的可用性、速率限制与合规性未做实测；若后续引入机翻兜底，需先验证端点稳定性与用户条款。
