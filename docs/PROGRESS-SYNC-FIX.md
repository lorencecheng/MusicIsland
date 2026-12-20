# v1.5（build 5）真机回归修复：进度不同步（P0）+ 锁屏封面占位（P1）

真机截图（张敬轩《笑忘书》，iPhone iOS 27.3，爱思助手自签覆盖安装 build 4 / v1.4）：
Apple Music 锁屏播放器 `0:35 / −3:57`，MusicIsland 锁屏卡 `0:01 · 剩 4:30`，卡片仍是蓝色音符占位封面。

## 一、P0 进度不同步：根因

1. **进度读到了 0**。`NowPlayingMonitor.refresh()` 只读 `MPMusicPlayerController.systemMusicPlayer.currentPlaybackTime`。
   iOS 26/27 上该属性对本 App 返回 `0`（`nowPlayingItem` 的 title / artist / playbackDuration 仍正常，所以歌名、时长是对的），
   于是每次快照都是 `elapsed = 0`、`capturedAt = now`。
2. **歌词卡看起来「对」是巧合**。《笑忘书》LRCLIB 第一行 `[00:24.48] 要背負個包袱 再 跳落大峽谷`、第二行 `[00:37.33] 煩惱 用個大網將你捕捉`。
   elapsed=0 时 `index(at: 0)` 返回 nil → `?? 0` → 窗口首行恒为第 0 行；true 0:35 恰好也落在第 0 行，所以 0:00–0:24 与 0:35 附近看起来一致，
   但显示进度从 0:00 起爬，歌词行切换比真实晚约 35 秒。
3. **同一份错误锚点被带到所有宿主**。`anchorElapsed = 0`、`anchorDate = now`，锁屏卡 / 灵动岛展开态 / 紧凑态 / 主界面 / 车载模式都用
   `anchorElapsed + (now - anchorDate)` 推导，所以三处一起从 0:01 起爬；刷新键触发 `refreshMatch()` 时也拿 `monitor.snapshot` 的 0 读数重锚。
4. **没有连续性兜底**。每次 0 读数都覆盖旧锚点，进度永远重置回 0。

## 二、P0 修复（`MusicIsland/NowPlayingMonitor.swift`）

`refresh()` 改为「四源进度解析」，所有读数先折算到**此刻的秒数**，再写入 `TrackSnapshot.elapsed + capturedAt`（下游唯一数据源不变）：

| 优先级 | 数据源 | 说明 |
|---|---|---|
| 1 | `player.currentPlaybackTime` | 公开 API；`> 0.5s` 且未被判定为「冻结」时采用（冻结 = 连续两次读数完全相同但连续性锚点已领先 > 2.5s） |
| 2 | 私有 `MediaRemote` 的 `MRMediaRemoteGetNowPlayingInfo` | `dlopen`/`dlsym` 弱链接，仅公开源不可用时每秒异步问一次；`kMRMediaRemoteNowPlayingInfoElapsedTime + PlaybackRate × (now − Timestamp)`；失败静默跳过 |
| 3 | `MPNowPlayingInfoCenter.default().nowPlayingInfo` | `ElapsedPlaybackTime + PlaybackRate`（有 `CurrentPlaybackDate` 用它外推，否则用首次观测时间做基线；也支持 `PlaybackProgress × duration`） |
| 4 | 连续性锚点 | 同一首歌（title+artist+整秒时长）上一次可信读数 + 墙钟外推；`UserDefaults.standard` 持久化，App 重启 / 挂起恢复后不会重置为 0 |

同时：
- `isPlaying` 以 `player.playbackState` 为主，`.stopped` 时用 `MPNowPlayingInfoCenter.default().playbackState` 兜底，避免暂停/恢复时锚点冻结错误。
- 刷新键（`consumeRefreshRequest` / `refreshMatch`）先 `monitor.refreshNow()` 取最新快照再重载歌词、重锚；刷新标记同时写 `UserDefaults.standard` 与 App Group（兼容自签环境 App Group 不可用、Intent 拉起 App 时观察者尚未注册）。
- 设置页新增「播放进度诊断」：显示本次采用的来源 + `player` / `info` / `rate` / `MediaRemote` / `锚点续推` 原始读数，便于真机截图核对。

## 三、P1 锁屏封面占位：根因与修复

根因是 **4KB 守卫把内嵌封面丢了**：`ArtworkStore.inlineThumbnail` 固定生成 ≤1400B 的 JPEG，JSON base64 后约 1.87KB；
《笑忘书》真实 29 行中文歌词的 ContentState 约 2.0KB，整包 ≈3.9KB > `3600` 阈值 → `makeState` 直接 `state.artworkData = nil`。
自签环境 App Group 容器里的封面文件锁屏快照进程也读不到，于是退化为蓝色音符占位。

修复：
- `LyricsCoordinator.makeState`：预算调到 3800B，且**优先保封面**——先量无封面的文字体积，文字本身超限才裁窗口尾部；再在剩余预算内从大到小挑内嵌封面（112 / 96 / 72 / 56 / 44px 多档 JPEG 候选）；极端情况再裁窗口；最后才丢封面。
- `ArtworkStore.inlineThumbnailCandidates(from:)`：生成由大到小的缩略图候选。
- 封面来源四路兜底：`nowPlayingItem.artwork` → `nowPlayingInfo[MPMediaItemPropertyArtwork]` → MediaRemote `kMRMediaRemoteNowPlayingInfoArtworkData` → iTunes Search API（`artworkUrl100` 换成 `300x300bb`，同一首歌只尝试一次）。
- `shouldPush` 新增：快照有封面而已下发状态无内嵌封面时补推一次。

## 四、本机验证（`tools/simulate_sync.py`，纯标准库数学模拟）

```bash
python3 tools/simulate_sync.py
```

覆盖场景（均按 0.5s tick + 两次 tick 之间 +0.37s 的 Widget 本地外推检查；宿主 = 锁屏 / 主界面 / 车载，同一套 `elapsed(at:)` 与歌词窗口算法）：

| 场景 | 结果 | 最大误差 |
|---|---|---|
| 1 正常 `currentPlaybackTime` 有效 | PASS | 0.000s |
| 2 raw 恒 0 + MediaRemote 兜底 | PASS | 0.000s |
| 3 raw 恒 0 + nowPlayingInfo（含 `CurrentPlaybackDate`） | PASS | 0.000s |
| 4 raw 恒 0 + nowPlayingInfo（静态基准） | PASS | 0.000s |
| 5 raw 恒 0 且无任何其他源（仅验证不重置 / 不崩溃） | LIMIT（无信息源，上限不可知的极端情况） | — |
| 6 raw 冻结在旧值 + MediaRemote 兜底 | PASS | 0.000s |
| 7 raw 恒 0 + nowPlayingInfo 陈旧 0 基准 + MediaRemote 兜底 | PASS | 0.000s |

每个通过场景内均包含：0:30 暂停 → 0:34 恢复 → 0:50 拖到 2:00 → 1:10 拖回 0:40 → 1:30 挂起 90 秒 → 3:20 按刷新键 → 3:30 切歌；歌词当前句与真值逐句比对一致。
封面预算（真实《笑忘书》29 行歌词，LRCLIB 取词）：整包 3476B（带译文 3531B），内嵌封面 1100B 且 29 行窗口全部保留；48 行极端长歌词：整包 3750B、保留 40 行 + 520B 封面。

说明：模拟脚本验证的是算法与状态机；Swift 编译与真机实际数据源可用性仍需 CI / 真机确认（详见下方验证口径）。

## 五、真机验证口径

1. 打开 App 播放任意 Apple Music 歌曲，核对锁屏卡时间 ≈ Apple Music 锁屏播放器时间（误差 ≤ 1 秒）；灵动岛展开态右上角进度、紧凑态左侧当前句应与锁屏一致；主界面歌名下方时间、进度条与锁屏一致。
2. 暂停：三处时间同时冻结；恢复：同时继续走。
3. 拖动进度条（向前 / 向后）：≤ 1 秒内三处与歌词当前句一起跳到新位置。
4. 切歌：歌名 / 封面 / 歌词窗口 / 进度同时更新。
5. 按锁屏卡片右上角刷新键：时间不清零，仍在原位附近；歌词重载。
6. 后台锁屏 1–2 分钟后回到桌面看卡片：时间仍与 Apple Music 一致。
7. 封面：锁屏卡 38pt 与灵动岛展开 22pt / 紧凑 26pt 显示真实专辑封面（非蓝色音符）。
8. 若仍有偏差：打开 App → 设置 →「播放进度诊断」截图，可直接看出 `player` / `info` / `MediaRemote` 哪一路有值、采用哪一路。