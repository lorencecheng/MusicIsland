# MusicIsland v1.7 发布前回归验证清单（礼部主责 · 吏部核查）

日期：2026-12-21 ｜ 基线：docs/REQUIREMENTS-v1.7.md ｜ 规则：docs/RULES.md
验证方式缩写：静态=代码走查+check_project 契约；模拟=算法数学模拟；CI=GitHub Actions 编译；真机=PENDING DEVICE（12/23 晚用户复测，替代验证已给）。
本轮环境无 Xcode/真机（Linux 云主机），凡真机项一律如实标 PENDING DEVICE，不以静态通过冒充真机通过。

## A. 锁屏同步与推进（R1/R9）

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| A1 | 锚点与读数同刻 | 走查 push：refreshNow() 在 anchorDate 之前；模拟 20s 网络延迟 | 滞后 ≤0.5s | 模拟：旧算法滞后 20s → 新算法 0.00s | 静态+模拟（check_project j-2） |
| A2 | 逐句自动切换 | 模拟 0.5s tick 对歌词边界 10.2/21.7/35.0s | 最大延迟 ≤1s | 模拟最大 0.30s；shouldPush 含行索引变化触发 | 静态+模拟 |
| A3 | 播放中 2.5s 心跳 / 暂停 20s | 走查 shouldPush heartbeat 分支 | 播放 2.5s、暂停 20s | 契约命中 `snapshot.isPlaying ? 2.5 : 20.0` | 静态 |
| A4 | 系统 timer 自走（时间/进度） | 走查锁屏 Text(timerInterval:)/ProgressView(timerInterval:) | 不依赖推送即自走 | 锁屏已播/剩余/进度条均系统 timer；暂停用静态条 | 静态 |
| A5 | TimelineView(context.date) 本地推导 | 走查 LyricsLiveActivity 锁屏闭包 | 点亮即按当前时刻选行 | TimelineView(.periodic 0.5s) 包裹，currentDateOverride 传入 | 静态 |
| A6 | 后台保活自愈 | 走查 BackgroundKeepAlive | 中断/媒体重置后自动恢复 | ensureRunning()+interruptionNotification+mediaServicesWereReset；volume=1.0 全零 PCM | 静态 |
| A7 | 黑屏 60s 点亮 ≤1s 误差 | 真机：播歌→锁屏→黑屏 60s→点亮对比 Apple Music | 差 ≤1s | PENDING DEVICE | 真机；替代=A1/A2 模拟+A4/A5 双通道走查 |
| A8 | 连续 3 分钟逐句切换 | 真机锁屏观察 3 分钟不点刷新 | 逐句自动切换 | PENDING DEVICE | 真机；替代=A2/A3 |
| A9 | 37s 滞后根因核对 | 真机设置页诊断：源/player[冻结]/playing/MR/锚点 | 无[冻结]且 playing=1 时实时推进 | PENDING DEVICE | 真机；替代=explicitPause/rawStalled 走查（stopped 不再误判冻结） |
| A10 | 刷新键兜底 | 真机点右下刷新 | 立即重读并重推 | PENDING DEVICE | 真机；替代=RefreshIntent→forcePushNow 链路走查 |

## B. 锁屏卡片改版（R2）

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| B1 | 只显示歌词 | 走查 LockScreenLyricsView | 无封面/歌名/歌手 | 契约命中：无 state.title/state.artist/ArtworkThumb；三行 上句淡/当前大字/下句淡 | 静态 |
| B2 | 底部不裁切 | 走查布局 | 无固定 minHeight，底部内边距 ≥12pt | padding(.bottom,13)，高度自适应 | 静态 |
| B3 | 弱化刷新键+极细进度 | 走查底行 | 1.5pt 进度线、10.5pt 时间、11pt 刷新图标 | 参数一致；时间/进度不抢视线 | 静态 |
| B4 | 真机锁屏外观 | 真机锁屏查看 | 三行歌词+底部完整 | PENDING DEVICE | 真机；替代=B1–B3+预览图 mock |

## C. 灵动岛（R3/R4）

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| C1 | 紧凑左句非空 | 走查 compactSnippet | 当前行 nil/空→「♪」；无同步歌词→「暂无歌词」 | 契约命中；3 字步进窗 0.9s/字 | 静态 |
| C2 | 紧凑限宽 | 走查 IslandCompactLeading | 3 字/44pt，13pt 白 96% | 参数化 maxChars/maxWidth；minimumScaleFactor 0.72 | 静态 |
| C3 | 受限宽度适配 | 走查 iOS 27 分支 + 真机双活动 | 双活动/横屏压 2 字/30pt、封面 22pt | IslandAdaptiveLeading/Trailing + @available(iOS 27.0) + 自定义编译条件 MUSICISLAND_IOS27_SDK 按 SDK 门控（API 实际 iOS 27.0+，Apple 文档核实）；当前 CI 为 iOS 26.5 SDK，该适配未编入，回退固定 3 字/44pt（minimumScaleFactor 0.72+截断保证左句可见）；完整自适应需 iOS 27 SDK 构建启用后真机复核 | 静态 + PENDING DEVICE |
| C4 | 极简态歌词+进度环 | 走查 IslandMinimal | 2 字歌词叠封面+进度环 | 2 字 10.5pt 白+黑 38% 遮罩+2.4pt 环 | 静态 |
| C5 | 展开三行+三键 | 走查 IslandExpandedView | 三行歌词+上一首/暂停/下一首 | 三行 12.5/18/12.5pt；三键 Button(intent:) 44×44 / 48×44 热区（吏部 I8 整改） | 静态 |
| C6 | 按键降级深链 | 走查 widgetURL | 点岛体拉起 App | musicisland://nowplaying + onOpenURL→handleDeepLink | 静态 |
| C7 | 展示位策略如实 | 走查 LiveActivityController | relevance 100 仅本 App 内排序 | relevanceScore 100+staleDate；跨 App 不保证（RESEARCH 结论） | 静态 |
| C8 | 真机紧凑/展开/极简 | 真机桌面不展开看左句；长按展开看三行三键；Apple Music 同播看双活动形态 | 左句步进可见；三键可点；受限时极简有歌词/进度 | PENDING DEVICE | 真机；替代=C1–C7+预览图 mock |

## D. 首帧与布局（R8）

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| D1 | 背景不参与布局 | 走查 RootView | 背景走 .background 修饰器 | 契约命中；WhiteGlassBackdrop 外层 frame+clipped | 静态 |
| D2 | NaN/Infinity 守卫 | 走查 barWidth/elapsed/progress | 布局量恒有限 | barWidth(proxyWidth:progress:) isFinite 守卫；ContentState.elapsed/progress 同 | 静态 |
| D3 | 无整树隐式动画 | 走查 WhiteGlassBackdrop | 封面到达不触发布局抖动 | 已移除 .animation(value:artworkData)；clipped ≥3 处 | 静态 |
| D4 | 冷启动/回前台/切歌首帧 | 真机三场景 | 立即与稳态一致 | PENDING DEVICE | 真机；替代=D1–D3 |

## E. 歌词内容（R5/R6）

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| E1 | 繁简全句转换 | Python 复算映射：《上海一九四三》混排句 | 全简体 | 「我对着黑白照片开始想像 爸和妈当年的模样 / 说着一口吴侬软语的姑娘缓缓走过外摊」全转（想像/想象均规范简体，映射取想像）；著→着（著名/著作/顯著保留） | 模拟（映射表实算） |
| E2 | 映射补全 | 对照 OpenCC TSCharacters | 61 个缺失差异字补入（開/戰/線/買/願/餘/麵/麼等） | 已补；表长偶数校验通过 | 静态+模拟 |
| E3 | 推送统一处理态 | 走查 push/loadLyrics/apply/paste | 下发与 UI 同为处理态；指纹用处理态 | push 内 processedLyrics 统一；四处指纹一致 | 静态 |
| E4 | 封面兜底链 | 走查 NowPlayingMonitor | iTunes 失败→网易云搜索→detail→picUrl | fetchNeteaseArtwork 契约命中；字节指纹去重补推 | 静态 |
| E5 | 真机封面/繁简 | 真机播《最佳位置》《上海一九四三》 | 真封面+全简体 | PENDING DEVICE | 真机；替代=E1–E4（网易云接口已实测命中赵学而《最佳位置》） |
| E6 | 偏移 ±0.5s 持久化 | 走查 adjustLyricOffset | 按歌持久化、±5s 封顶、立即重推 | 既有逻辑未改；契约覆盖 | 静态 |

## F. 小组件（R7）

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| F1 | 三家族 | 走查 MusicIslandWidget | systemSmall/Medium/accessoryRectangular | 契约命中 | 静态 |
| F2 | 时间轴预排 | 走查 TodayWidgetProvider | 未来 2h 每句开始时刻 entry+15min 重载 | 已实现；系统预算内到点切句 | 静态 |
| F3 | 深链 | 走查 widgetURL | 点击拉起 App | musicisland://today?source=widget | 静态 |
| F4 | 空态 | 走查 WidgetSnapshot/EmptyView | 无歌词「暂无歌词」 | 契约命中 | 静态 |
| F5 | 工程嵌入 | CI 组装 IPA | 两个 appex 均在 PlugIns | 待本轮最终 CI 回写 | CI |
| F6 | 真机添加/渲染/点击 | 真机添加三种小组件并点击 | 渲染正常、深链拉起 | PENDING DEVICE | 真机；替代=F1–F5+预览图 mock |

## G. 打磨项（P1–P13）

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| G1 | 锁屏深色变体 | 走查 colorScheme→isDark | 深底白字、对比度达标 | 墨底 78%+白 16/10/7% 渐变；主字白、次字白 72%（最差浅壁纸叠加组合 ≥4.5:1，吏部 I2 整改） | 静态 |
| G2 | 主 App 深色不破版 | 走查 preferredColorScheme | 强制浅色（既定裁决） | RootView/Settings 均 .light | 静态 |
| G3 | 动态字体 | 走查 Typography.uiFont | UIFontMetrics 上限 1.6× | 契约命中；岛内固定字号 | 静态 |
| G4 | 首启引导 | 走查 OnboardingView | 一次性+设置可重看+权限路径+保活风险 | 契约命中（实时活动/后台保活文案在） | 静态 |
| G5 | 清缓存确认 | 走查 SettingsView | confirmationDialog 二次确认 | 契约命中 | 静态 |
| G6 | VoiceOver | 走查标签 | 交互控件有标签 | 三键/刷新/引导行有标签；歌词区 combine；偏移按钮在设置页（v1.7.1 起首页内联偏移已移除，按钮文案 延后/提前/归零） | 静态 |
| G7 | 空态/错误态文案 | 走查 RootView/Settings | 未在播放/暂无歌词/匹配失败/导入失败有指引 | 均在（含下一步指引） | 静态 |
| G8 | 翻译兜底 | 走查 tlyric+TranslationBridge | 源站优先、系统翻译兜底、扩展不联网 | 既有逻辑未改 | 静态 |
| G9 | 逐字高亮/悬浮歌词 | 规格书 P3/P8 | 本轮不做并说明 | RESEARCH 结论：行级源无字级戳；PiP 沙盒限制 | 静态（裁决留痕） |
| G10 | 真机深色/动态字体/VoiceOver | 真机切换验证 | 不破版、可读 | PENDING DEVICE | 真机；替代=G1–G6 |

## H. 工程与出包

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| H1 | 静态自检 | python3 tools/check_project.py --skip-shots | PASS 全绿 | PASS 26 / WARN 0 / FAIL 0（v1.7.1 起 32 项契约+2 模拟） | 静态 |
| H2 | 三 target/依赖/嵌入 | check_project (c)(e) | App 18/LiveActivity 13/TodayWidget 7；依赖 2 扩展 | PASS | 静态 |
| H3 | App Group/Bundle ID | check_project (d) | 三份 entitlements 一致 | PASS | 静态 |
| H4 | 最终 CI | 推送后 GitHub Actions | SUCCESS | v1.7.2 build 9：Run 232 SUCCESS（commit b22b752，Xcode 26.6 / iOS 26.5 SDK，1m33s）；此前 v1.7.2 首推 Run 228 FAILURE（SecTask* 在 appex 作用域不可用，已改 dlsym 修复，见 #228）；v1.7.1 build 8：Run 212 SUCCESS；v1.7 build-197 为 Run 197 SUCCESS | CI |
| H5 | IPA 核验 | 解包 Info.plist | 主 App+两 appex 均 1.7.0/9；PlugIns 两个 | build-232 IPA 1,115,476 B，sha256 44675179880db3eb66a29b7bffbf0be9f1728c97d900a3151893ea0d78204300；主 App `com.lorence.musicisland` + LiveActivity.appex + TodayWidget.appex 均 1.7.0/9 ✓，未签名；build-212 为 1.7.0/8（历史包勿当新版） | CI+解包 |


## I. v1.7.1 UI 精简（build 8，用户对 build-197 界面反馈）

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| I1 | 首页白卡仅设置入口 | 走查 RootView.infoCard + 静态契约 | 无「苹果白色玻璃/唯一外观」行、无 AppearanceSwatch；仅 设置 一行（图标+副标题+chevron） | 契约命中：`Text("唯一外观` 不在 RootView；`AppearanceSwatch(` 不在 RootView；`slider.horizontal.3` 在；白卡仅一个 NavigationLink | 静态+预览图 style-01 |
| I2 | 首页无单主题冗余文案 | 全文 grep RootView/Onboarding/Settings 的「唯一外观/外观/主题/风格」 | 用户可见文案无残留 | grep 仅注释与 IslandTheme 枚举定义；首页/引导/设置用户文案无 | 静态 |
| I3 | 首页无重复偏移行 | 走查 RootView | 歌词区下方无 ± 偏移控件 | `offsetControls` 已移除；`sensoryFeedback(.selection, trigger: coordinator.lyricOffset)` 仍保留（设置页调节时仍触发） | 静态 |
| I4 | 设置页无无效开关 | 走查 SettingsView/LyricsCoordinator | 无「像素滚动歌词」开关 | `像素滚动`/`marqueeScrollEnabled` 均不在设置页与 Coordinator；「播放」分组 5 项 | 静态 |
| I5 | 设置页分组与合并 | 走查 SettingsView List | 播放 / 歌词偏移校准（按歌曲记住）/ 歌词匹配 / 诊断（开发者）四组；清空缓存行尾「已缓存 N 首」；无 歌词源状态/缓存歌曲 独立行 | 契约命中（4 个 header + 已缓存文案 + 两行不存在） | 静态 |
| I6 | 设置页诊断折叠 | 走查 SettingsView | DisclosureGroup 折叠，说明精简为一句 | `诊断（开发者）` header + `播放进度诊断` Label + DisclosureGroup | 静态 |
| I7 | 清缓存二次确认仍可用 | 走查 confirmationDialog | 仍带首数计数与封面不受影响说明 | 契约命中 | 静态 |
| I8 | build 号 1.7.0/8 | 读 project.yml/pbxproj + CI IPA plist | 三 target 均 1.7.0 / 8 | build-212 解包核验三 target 均 1.7.0/8 ✓（project.yml 3 处 + pbxproj 6 处 = 8） | CI+解包 |
| I9 | 真机首页/设置页视觉与交互 | 真机打开首页看白卡只剩设置；进设置逐项点按；调偏移后锁屏生效；清缓存确认弹窗；诊断展开 | 与预览图一致、可点、无裁切 | PENDING DEVICE | 真机；替代=I1–I7 + 预览图 style-01 / v17-settings（设计 mock） |

## J. v1.7.2 真机 4 缺陷修复（build 9，用户对 build-212 的实拍反馈）

**背景**：用户 12-21 晚用 build-212（v1.7.1 build 8）在 iOS 27.3 真机提前复测，4 张实拍：①锁屏实时活动卡整张空白毛玻璃；②灵动岛极简态圆环内只剩单字「孩」「路」；③负一屏/桌面 systemSmall 小组件「暂无正在播放」；④设置页「播放」分组核对。用户补充：**主界面同曲《她已不再是那个女孩》有正常显示歌词** → 歌词匹配成功，问题在「主界面 → 锁屏 Live Activity / Widget 扩展」链路。

| # | 项 | 怎么验 | 预期 | 实测 | 验证方式 |
|---|----|--------|------|------|----------|
| J1 | 锁屏卡不再空白（根因） | 走查 LyricsLiveActivity 锁屏闭包 + 静态契约 | 锁屏段无 TimelineView 包裹，直接 `LockScreenLyricsView(state: context.state)`；灵动岛段不动 | 契约命中：`LockScreenLyricsView(state: context.state)` 在；`dynamicIsland:` 之前无 `TimelineView(`；expanded/compact 仍用 TimelineView。根因：真机已确认锁屏不执行 TimelineView，v1.7 包裹导致整个闭包体不渲染 | 静态 + CI 编译 |
| J2 | 锁屏空态文案明确 | 走查 LockScreenLyricsView / LyricTimeline | 无逐行歌词：当前句「暂无歌词」+ 次行指引「打开 MusicIsland 匹配歌词」；不会白卡 | 代码路径：`hasSynced = hasSyncedLyrics && !window.isEmpty`；false 时 previous=nil、next=指引；true 时三行正常；current=currentText（空/无行→「暂无歌词」） | 静态 |
| J3 | 锁屏行切换仍更新 | 走查 shouldPush / tick | 行索引变化立即推 + 播放中 2.5s 心跳 + drift>2s + 播放态变化 | 既有逻辑未改（`displayLineIndex != lastPushedLineIndex`、`isPlaying ? 2.5 : 20.0`、`drift > 2.0`）；j 模拟最大延迟 0.30s ≤1s | 静态 + 模拟 |
| J4 | 极简单字根因（空格入窗） | 走查 compactSnippet + LRCLIB 同步歌词 | 空白不计入步进窗，2 字窗恒为 2 个实字 | LRCLIB #39088562 歌词含空格断句：「她相信一切会有 更好的安排」「當我回頭望 我走過好漫長的路」「那一夜那個女孩 她再也不會回來」；旧窗口滑到「空格+字/字+空格」只剩 1 可见字（孩/路）。现 `filter { !$0.isWhitespace }` 后切窗 | 静态 + 数据比对 |
| J5 | 极简态排版防截断 | 走查 IslandMinimal + 预览 mock | 10pt bold + fixedSize + 遮罩 0.46；无歌词窄窗显示「无词」 | 契约命中；v17-island-minimal.png 重渲染（设计 mock，显示 2 字「我对」） | 静态 + 预览 |
| J6 | 紧凑态同步受益 | 走查 IslandCompactLeading | 3 字步进窗同样剔除空白 | 共用 `compactSnippet`，maxChars=3/44pt 不变 | 静态 |
| J7 | App Group 候选解析 | 走查 IslandTheme | Info `MusicIslandAppGroup` → 签名 entitlements（SecTask，dlsym）→ `ALTAppGroups` → 默认；去重保序；失败安全 [] | 契约命中；CI #228 暴露 appex 直接引用 SecTask* 编译失败 → 改 dlopen+dlsym（#232 编译通过）；`appGroupID = candidates.first` | 静态 + CI |
| J8 | 小组件镜像写/扫读 | 走查 TodayWidgetStore | 写：逐候选（仅 containerURL 可用）UserDefaults.set+synchronize + 原子写容器 JSON；读：逐候选两通道取 updatedAt 最新；clear 同清理 | 契约命中；`save` 返回写入成功的 group 串；文件 `today-widget-snapshot.json` | 静态 + CI |
| J9 | 歌词未匹配也落快照 + 诊断上屏 | 走查 Coordinator / SettingsView | lyrics=nil 仍写快照（hasLyrics=false；标题/歌手可显）；设置页诊断区显示「小组件桥接：…」 | 契约命中：`publishWidgetIfNeeded(snapshot: snapshot, lyrics: lyrics, now: Date())`、`firstPublish`、`TodayWidgetStore.save(widgetSnapshot)` 返回值写 `widgetBridgeStatus`；SettingsView 诊断 DisclosureGroup 含该行 | 静态 |
| J10 | 小组件空态文案 | 走查 MusicIslandWidget | 无快照：「暂无正在播放」+「轻点打开 MusicIsland 播放并刷新歌词」；快照无歌词：「暂无歌词」 | 代码走查（EmptyTodayWidgetView / WidgetSnapshot.currentText） | 静态 |
| J11 | 设置页「播放」分组 | 走查 SettingsView | 首组 header「播放」+ 5 行（翻译/繁简/保活/车载/引导），位于偏移校准之前 | SettingsView 首 Section（L34–57）；截图 4 为下滚中段未入镜，无需改动 | 静态 |
| J12 | build 号 1.7.0/9 | project.yml/pbxproj + 解包 IPA | 三 target 均 1.7.0/9，两 appex，未签名 | build-232 IPA 解包：主 App / LiveActivity.appex / TodayWidget.appex 均 1.7.0/9；project.yml 3 处 + pbxproj 6 处；未签名 ✓ | CI + 解包 |
| J13 | 真机复测（锁屏/灵动岛/小组件） | 真机装 build-232：Apple Music 播《她已不再是那个女孩》→ 锁屏看三行歌词+极细进度线+时间+刷新键；桌面/锁屏看灵动岛极简态/紧凑态 2–3 个实字；负一屏与桌面看 systemSmall 歌名歌手+当前句；若小组件仍空，进设置→诊断（开发者）展开看「小组件桥接」行并截图回报 | 与预期一致 | PENDING DEVICE | 真机；替代=J1–J12 |

## 结论（发布准入用）

- 静态/模拟/CI 可验项：本轮全部通过（H4/H5 已回写 build-232；J 节 J1–J12 全部静态/CI 可验结论）。
- 真机项：A7/A8/A9/A10/B4/C8/D4/E5/F6/G10 + v1.7.1 I9 + v1.7.2 J13 共 12 组 PENDING DEVICE，替代验证已给，12/23 晚用户按本清单复测。
- 吏部核查结论与发布投票记录见交付说明（docs/RELEASE-REVIEW-v1.7.md 第三轮）。