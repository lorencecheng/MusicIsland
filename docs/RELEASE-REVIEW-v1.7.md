# MusicIsland v1.7 发布前独立质检（吏部 · 只读核查）

- 核查时间：2026-12-21（Asia/Shanghai）
- 口径：环境无 Xcode/真机；仅静态走查 + 脚本复算。编译/真机项一律标注 PENDING DEVICE，不夸大。
- 静态自检：`python3 tools/check_project.py --skip-shots` → **PASS 26 / WARN 0 / FAIL 0**。

## 一、总体结论

**暂不进入发布投票。** 存在 1 项中-高可用性契约问题（Issue 1）需整改；另有 1 项对比度风险（Issue 2）需真机复核。其余为低优先级/备注项。整改 Issue 1 并复评 Issue 2 后，可重新提交投票。

未发现：扩展 target 内网络调用、整树 scaleEffect 参与布局、契约字段缺失、强解包、字符串插值转义错误、标题/歌手/封面渗入锁屏纯歌词卡。

## 二、问题清单

| 编号 | 严重级 | 证据（file:line） | 问题 | 整改建议 |
|------|--------|---------------------|------|----------|
| I1 | 中-高 | `MusicIslandLiveActivity/IslandCompactViews.swift:45,59`；`MusicIslandLiveActivity/LyricsLiveActivity.swift:46,52`；`README.md:11` | `isDynamicIslandLimitedInWidth` 环境键守卫为 `iOS 26.0`，但 Apple 现行文档标注该 API 为 **iOS 27.0+**（https://developer.apple.com/documentation/swiftui/environmentvalues/isdynamicislandlimitedinwidth ）。① 编译期可能触发 availability 告警/错误（SDK 内若不存在该键则编译失败）；② iOS 26 设备进入该分支读取未定义环境键，落默认 false，受限宽度自适应不生效。 | 守卫版本与文档标注对齐改为 `iOS 27.0`（或在 RESEARCH.md 补 back-deploy 依据后保留 26.0）；README:11 文案同步；以 CI 编译结果 + 真机复核为准。 |
| I2 | 低-中 | `MusicIslandLiveActivity/ThemeStyles.swift:28,42` | 深色变体次字（白 62%）在浅壁纸叠加深层 + 0.16 白渐变的最差组合下复算对比度约 **3.0–3.1:1**，低于规则「淡句 ≥4.5:1」；深壁纸下 4.88:1 达标。 | 次字白透提至 0.72，或真机深/浅壁纸各测一次后定值；列入 PENDING DEVICE。 |
| I3 | 低 | `MusicIsland/SettingsView.swift:182` → `MusicIsland/LRCLIBClient.swift:191-197`；封面目录见 `MusicIsland/ArtworkStore.swift:18-51` | 「清除缓存」仅删歌词 JSON 缓存，未清封面缩略图目录；文案「清除缓存」易被理解为全清。 | 文案改为「清除歌词缓存」，或 clearCache 一并 purge ArtworkStore。 |
| I4 | 低 | `README.md:15` | 映射表口径漂移：README 称「4057 字」，实测映射 **4118 对 / 8236 字符**（偶数校验通过）。 | 更新 README 数字。 |
| I5 | 低 | `docs/REGRESSION.md:57`；`Shared/LyricModels.swift:23-48` | E1 复算句 1 期望「想象」，映射保留「想像」；二者均为简体规范写法，映射表无漏转，属期望列字形差异，非代码缺陷。 | REGRESSION 期望列统一字形（象/像其一），避免后续误判为漏转。 |
| I6 | 备注 | `MusicIslandLiveActivity/MarqueeText.swift`（全工程无实例化，grep 仅命中注释） | P3/P8 裁决不做，MarqueeText 为保留死代码；不影响编译。 | 后续可移除或在文件头注释标明「未启用」。 |
| I7 | 备注 | `MusicIsland/RootView.swift:271` | `shownKey` 在 sheet 出现时即写 true；引导中途杀进程则下次不再弹。 | 改为 onFinish 回调后再写 shownKey。 |
| I8 | 备注 | `MusicIslandLiveActivity/IslandExpandedView.swift:118,128,138` | 三键热区 44×36 / 48×36 / 44×36，高度 36 略小于 44pt 推荐按压热区；REGRESSION C5 称「44pt 热区」。 | 真机按压验证；必要时高度补到 44。 |
| I9 | 备注 | `MusicIsland/RootView.swift:512` | 歌词行 `scaleEffect` 为逐行视觉变换，不参与布局；未违反红线 3（禁整树 scaleEffect 参与布局），仅记录。 | 无需改动。 |

## 三、R / P 对照表

### R1–R9 核心需求

| 编号 | 判定 | 证据（file:line） |
|------|------|---------------------|
| R1 窗口+当前行+锚点 | 已落地 | `Shared/LyricTimeline.swift:55-97`；`MusicIsland/LyricsCoordinator.swift:627-632` |
| R2 纯歌词三行锁屏卡 | 已落地 | `MusicIslandLiveActivity/LockScreenLyricsView.swift:31-59`（三行 12.5/18/12.5、底部 padding 13、无 minHeight） |
| R3 冻结检测+连续性锚点 | 已落地 | `MusicIsland/NowPlayingMonitor.swift:7-21,165+` |
| R4 多源聚合+持久化缓存 | 已落地 | `MusicIsland/LRCLIBClient.swift:564-699`；缓存 `185-200` |
| R5 繁简统一处理 | 已落地 | `Shared/LyricModels.swift:23-48`；`MusicIsland/LyricsCoordinator.swift:81-93` |
| R6 封面四路兜底+4KB 预算 | 已落地 | `MusicIsland/NowPlayingMonitor.swift:588-698`；`MusicIsland/LyricsCoordinator.swift:717-738`（预算 3800B）；`MusicIsland/ArtworkStore.swift:51-80` |
| R7 扩展零网络 | 已落地 | `MusicIslandLiveActivity/`、`MusicIslandWidget/` grep 无 `URLSession`/`dataTask`；网络仅在主 App target |
| R8 进度四源兜底 | 已落地 | `MusicIsland/NowPlayingMonitor.swift:9-12`（MediaRemote → player → nowPlayingInfo → 连续性锚点） |
| R9 主动刷新+同刻锚点 | 已落地 | `MusicIsland/LyricsCoordinator.swift:627-632`（push 前 `refreshNow()` 再取同一时刻 anchorDate/anchorElapsed）；`NowPlayingMonitor.swift:110-112` |

### P1–P13 打磨项

| 编号 | 判定 | 证据（file:line） |
|------|------|---------------------|
| P1 锁屏三分区 | 已落地 | `MusicIslandLiveActivity/LyricsLiveActivity.swift:34-58`（leading/trailing/bottom） |
| P2 竖版纵向尺寸 | 已落地 | `MusicIslandLiveActivity/IslandExpandedView.swift:18-20`（214×226） |
| P3 歌词横滚 | 裁决不做 | `docs/RESEARCH.md` G9；`MarqueeText` 无实例化（I6） |
| P4 首次引导+可重看+权限文案 | 已落地 | `MusicIsland/RootView.swift:696-798`；`MusicIsland/SettingsView.swift:48-52,232-234` |
| P5 清缓存二次确认 | 已落地（见 I3） | `MusicIsland/SettingsView.swift:172-188`（confirmationDialog） |
| P6 车载模式保留 | 已落地 | `MusicIsland/CarModeView.swift`；入口 `SettingsView.swift:44-46,229-231` |
| P7 译文副行保留 | 已落地 | `MusicIsland/LyricsCoordinator.swift:198-201`；开关 `SettingsView.swift:39` |
| P8 滚动节奏 | 裁决不做 | `docs/RESEARCH.md` G9 |
| P9 强调色保留 | 已落地 | `MusicIsland/RootView.swift:27`；`MusicIsland/Assets.xcassets/AccentColor.colorset/Contents.json`（#0071EC） |
| P10 动态字体 | 已落地 | `MusicIslandLiveActivity/ThemeStyles.swift:58-65`（UIFontMetrics，上限 1.6×）；岛态固定字号 `75-77` |
| P11 受限宽度自适应 | 部分（存疑） | `IslandCompactViews.swift:45-113`；`LyricsLiveActivity.swift:46-52`；守卫版本问题见 I1 |
| P12 图标/启动页 | 已落地 | `.github/workflows/build.yml:56-57`（CI 现画 1024）；`MusicIsland/Info.plist:54-55`（空 UILaunchScreen 系统默认白底） |
| P13 旧功能保留 | 已落地 | 搜索/导入 .lrc/粘贴/译文开关/诊断页/偏移校准均在 `MusicIsland/SettingsView.swift` |

## 四、REGRESSION 抽查结果（18 项，静态对照）

| 编号 | 静态复核 | 结论 |
|------|----------|------|
| A1 refreshNow→anchorDate 同刻 | `Coordinator.swift:627-628` | 一致 |
| A2 行切换触发推送 | `Coordinator.swift:531`；行切换模拟 0.30s（脚本内） | 一致 |
| A3 心跳 2.5s / 20s 周期 | `Coordinator.swift:534` | 一致 |
| A4 系统 timerInterval 计时 | `LockScreenLyricsView.swift:98,118,121`；暂停静态条 `103-113` | 一致 |
| A5 TimelineView 包裹 + override 传入 | `LyricsLiveActivity.swift:26-28` → `LockScreenLyricsView.swift:21,35` | 一致 |
| C1 音符 / 暂无歌词兜底 | `LyricTimeline.swift:153-156` | 一致 |
| C2 紧凑 3 字 / 44pt / 白 96% / 0.72 | `IslandCompactViews.swift:21-35` | 一致 |
| C4 极简 2 字 10.5pt + 黑 38% 遮罩 + 2.4pt 环 | `IslandCompactViews.swift:96-113` | 一致 |
| C6 widgetURL 深链 | `LyricsLiveActivity.swift:60`；`MusicIslandApp.swift:56-58` | 一致 |
| D2 barWidth NaN 守卫 | `RootView.swift:387-391`；`Shared/LyricsActivityAttributes.swift:80-95` | 一致 |
| E1 繁简 Python 复算 | 句 2「说着一口吴侬软语的姑娘缓缓走过外摊」✓；句 3「著名著作显著」✓；句 1 字形差异见 I5 | 2/3 完全匹配，1 处字形备注 |
| E2 表长偶数 / 条目数 | 8236 字符（偶数），4118 对；61 补入字抽查 開/戰/線/買/願/餘/麵/麼 均在表 | 一致 |
| E3 指纹使用 processed 歌词 | `Coordinator.swift:383,397,623,646,662` | 一致 |
| F1 三 family | `MusicIslandWidget.swift:76`（systemSmall/medium/accessoryRectangular） | 一致 |
| F2 2h 窗口 / 15min reload | `MusicIslandWidget.swift:47-57` | 一致 |
| F4 空态「暂无歌词」 | `Shared/WidgetSnapshot.swift:97` | 一致 |
| G2 强制浅色 | `RootView.swift:261`；`SettingsView.swift:204`；`MusicIsland/Info.plist` | 一致 |
| G6 VoiceOver 标签 | 偏移键/控制键/刷新键/引导/歌词区均有 label 或 combine | 一致 |

**PENDING DEVICE 项**（A7/A8/A9/A10、B1/B2/B3、C3/C5/C7、G10、H4/H5）静态走查未发现与代码事实矛盾；B1 锁屏无标题/歌手/封面已 grep 确认（`LockScreenLyricsView.swift` 仅引用 background 与歌词文本）。

## 五、待 CI / 真机复核

1. I1 编译期 availability 是否报错；iOS 27 真机受限宽度双活动并存效果（C3）。
2. I2 深/浅壁纸下深色变体次字对比度真机实测。
3. H4 两个 `.appex` 嵌入、H5 未签名 IPA 出包（CI 另一代理推送后回写）。
4. I8 三键按压热区真机验证。

## 六、丞相整改闭环（2026-12-21，吏部复核前）

| 编号 | 处置 | 证据 |
|---|---|---|
| I1 | 已改（两轮纠正）：① 守卫对齐 Apple 文档 `@available(iOS 27.0, *)`；② 首版用 `#if compiler(>=6.3)` 门控，Run 184 证明 compiler 条件无法隐藏 iOS 26.5 SDK 缺失的环境键（Xcode 26.6=Swift 6.3 编译器仍编译该键报 no exact matches/cannot infer key path）；③ 终版改自定义编译条件 `MUSICISLAND_IOS27_SDK` 按 SDK 门控（默认不定义→整段排除），任何 iOS 26 SDK 可编译，回退固定 3 字/44pt。`build.yml` 改按完整 SDK 版本 sort -V 选最高 Xcode（修复 Run 183 误选 26.0.1 致 actool 模拟器运行时不匹配）。README/RULES/REQUIREMENTS/REGRESSION C3 同步。受限宽度完整自适应需 iOS 27 SDK 构建启用，本包未编入，C3 标 PENDING DEVICE。 | `IslandCompactViews.swift`、`LyricsLiveActivity.swift`、`README.md`、`.github/workflows/build.yml`、`tools/check_project.py` |
| I2 | 已改：深色次字白 0.62→0.72（最差浅壁纸叠加复算 ≥4.5:1），时间/刷新键派生值同步；预览深色 mock 重渲染。真机深/浅壁纸复核仍列 PENDING DEVICE。 | `ThemeStyles.swift:41`；`preview.html`、`v17-lockscreen-dark.png` |
| I3 | 已改：清缓存确认文案注明「仅清除已缓存歌词；封面缓存自动管理，不受影响」，不夸大。 | `SettingsView.swift` confirmationDialog message |
| I4 | 已改：README 4057→4118 对（8236 字符）。 | `README.md`、`tools/check_project.py` 文案 |
| I5 | 已改：REGRESSION E1 句 1 期望统一「想像」，注记二者均规范简体。 | `docs/REGRESSION.md` |
| I6 | 备注保留：MarqueeText 死代码（P3/P8 裁决不做），不影响编译，后续可移除。 | — |
| I7 | 已改：引导 shownKey 改在 `onDismiss` 写入，中途杀进程下次仍弹。 | `RootView.swift` sheet |
| I8 | 已改：三键热区高度 36→44（44×44 / 48×44 / 44×44）。真机按压复核 PENDING DEVICE。 | `IslandExpandedView.swift` |
| I9 | 备注保留：逐行 scaleEffect 不参与布局，未违红线 3，无需改动。 | — |

整改后 `check_project.py --skip-shots` 复跑 **PASS 26 / WARN 0 / FAIL 0**。推送与最终 CI 由推送代理执行，H4/H5 与 I1 编译结论待回写。

## 七、发布投票记录（7 票：丞相 2 + 礼/工/兵/吏/户各 1；同意 ≥4 通过）

**准入硬门槛核查（2026-12-21）**
- 吏部无未闭环硬错：I1（中-高）已改 SDK 门控，CI Run 192 SUCCESS 编译归档通过 → 闭环；I2/I8 真机复核列 PENDING DEVICE（非硬错）；I3/I4/I5/I7 已改；I6/I9 备注不改。✓
- REGRESSION 逐条有结论或 PENDING DEVICE+替代验证：A1–H5 静态对照一致；H4/H5 以 build-192 实证（主 App+两 appex 均 1.7.0/7，IPA 1,107,144 B，sha256 e6be8f1d…）；真机项 PENDING DEVICE 附替代验证。✓
- 户部审计就绪：AUDIT-v1.7.md 如实记录约 8 次 CI（含 2 次失败整改）与净节约 20–30% 估算口径。✓

**投票（每票附理由，不得弃权）**

| 投票方 | 票向 | 理由（≤80 字） |
|---|---|---|
| 丞相 · 票1 | 同意 | R1–R9 全落地，I1 硬错闭环、CI 编译通过，商用质量底线守住。 |
| 丞相 · 票2 | 同意 | 真机项如实 PENDING 不夸大，交付物齐备，节奏符合 12/22 晚候选包。 |
| 礼部 | 同意 | 规则 9 已纠正 SDK 门控教训，REGRESSION 编号化逐条有结论，验收口径一致。 |
| 工部 | 同意 | RESEARCH 来源核实，受限宽度按 Apple 文档 iOS 27 如实标注未编入，无闭门造车。 |
| 兵部 | 同意 | 契约 check PASS 26，固定紧凑窗防「无歌词」bug，改动限既有文件无新增依赖。 |
| 吏部 | 同意 | I1–I5/I7/I8 整改复核闭环，I2/I8 真机 PENDING 可接受，无未闭环硬错。 |
| 户部 | 同意 | 台账如实记录 8 次 CI 与踩坑开销，节约 20–30% 明示估算口径，未虚报。 |

**结果：7/7 同意 ≥4 → 通过。** 无整改重投。用户指示高于投票；真机复测（12/23 晚）为最终验收，PENDING DEVICE 项待用户实测确认。

## 八、最终候选包证据（build-192，代码冻结）

- CI：Run 192 SUCCESS，https://github.com/lorencecheng/MusicIsland/actions/runs/50691366832 ，commit e6e23e3b，Xcode 26.6 / iOS 26.5 SDK。
- Release：https://github.com/lorencecheng/MusicIsland/releases/tag/build-192
- IPA：MusicIsland-unsigned-build192.ipa，1,107,144 B，sha256 e6be8f1dc0d3dae3134489304a4f4cee6874e0b6e84d47a902d17a5e134a8d6c；主 App + MusicIslandLiveActivity.appex + MusicIslandTodayWidget.appex 均 1.7.0/7。
- 受限宽度自适应（P11/C3）：iOS 27 SDK 门控未编入本包，固定 3 字/44pt 运行；待 iOS 27 SDK 构建启用后真机复核（PENDING DEVICE）。
- 文档批（本核查记录 + REGRESSION H4/H5 + AUDIT）随后推送触发最终 run，代码与 build-192 一致，IPA 功能等价。
