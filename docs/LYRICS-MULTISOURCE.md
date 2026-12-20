# v1.6 歌词多源聚合与手动兜底

## 一、为什么之前「很多歌没有歌词」

实测 90 首常见华语歌（用 iTunes Search 取 Apple Music 的标题 / 歌手 / 时长，按旧算法查询 LRCLIB）：

- 旧算法命中 76/90（84%）。失败原因：
  1. **繁简不匹配（最大头）**：港台区 Apple Music 返回繁体（演員 / 薛之謙、說愛你 / JOLIN蔡依林、櫻花樹下 / 張敬軒），LRCLIB 条目多为简体，`/api/search?track_name=&artist_name=` 精确匹配直接 0 结果；反之亦然。
  2. **版本后缀**：`(Live)`、`(Live Take)` 等后缀导致 LRCLIB 精确查询 0 结果。
  3. **时长容差太严**：固定 ±3s，现场版 / 重制版差 9s 直接判未命中；LRCLIB 部分条目 duration=0（未知）被当作差整首歌时长。
  4. **单一来源**：LRCLIB 没有的（如部分现场版、新歌）没有兜底。
  5. **别名歌手**：如「王菲」条目写作「Faye Wong」。
- 改进后的 LRCLIB 匹配（繁简折叠 + 清洗括号/版本后缀 + 主歌手拆分 + title-only 与 q 模糊查询 + 分档时长容差 + 统一打分）在同样本上命中 85/90（叠加 /api/get 原路径约 86）；剩余 5 首基本由网易云兜底。

## 二、多源接力（`MusicIsland/LRCLIBClient.swift`）

顺序：**LRCLIB → 网易云音乐 → QQ 音乐 → 酷狗**，任一命中即返回；全部失败抛 `notFound`（文案：未匹配到逐行歌词（LRCLIB / 网易云音乐均未收录））。均带 6~8s 超时、失败静默、统一 `Caches/Lyrics/<sha256>.json` 缓存。

- **LRCLIB**：`/api/get` 多变体 → `/api/search` 多变体收集候选，统一 `scoreMatch` 打分：标题相等 3 / 包含 2.55；歌手相等或包含 2；时长差 ≤3s 2、≤6s 1.44、≤10s 0.9、≤15s 0.4；防误配（歌手对不上必须标题完全一致且时长差 ≤3s）。时间轴校验：≥3 行、首行 ≤ 时长 85%、末行 ≤ 时长 +3s。
- **网易云音乐**：`music.163.com/api/search/get/web?s=歌名 歌手&type=1&limit=10` → 打分取前 4 → `api/song/lyric?id=&lv=-1&kv=-1&tv=-1`；同时解析 `tlyric` 按时间轴映射为「原文行 → 译文行」，写入 `SyncedLyrics.translations`，Coordinator 合并进 `translations`，锁屏/Ap内译文副行无需 Apple Translation 即可直接显示。过滤开头 `作词 : / 作曲 : / 编曲 :` 等制作信息行。
- **QQ 音乐**：`c.y.qq.com/soso/fcgi-bin/client_search_cp` 搜索 → `c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=&format=json&nobase64=1`；处理 base64 兜底与 HTML 实体。
- **酷狗**：`mobilecdn.kugou.com/api/v3/search/song` 搜索 → `krcs.kugou.com/search` 取 id/accesskey → `lyrics.kugou.com/download?...&fmt=lrc` base64 解码；KRC 加密格式直接跳过。
- 说明：构建机访问 QQ / 酷狗返回 5xx/503（云端出口限制），这两路未能在本机实测，代码按公开接口格式实现且任何失败都静默返回 nil，不影响网易云与 LRCLIB 路径。

## 三、手动兜底

- **搜索歌词（多源）**：设置页 →「歌词匹配」→「搜索歌词（多源）」，可改歌名/歌手；结果列出 来源 / 歌名 / 歌手 / 时长 / 首句预览；点选即 `provider.bind`：写 `Application Support/ManualLyrics/<sha256(歌名|歌手)>.json` 持久绑定 + 当前缓存槽位，之后 `fetch` 优先返回绑定结果，自动匹配永不覆盖。
- **从文件导入 .lrc**：设置页 →「从文件导入 .lrc」调系统 Files 选择器，读取 UTF-8 / UTF-16 文本后走手动绑定持久化。
- **手动粘贴 LRC**：保留，同样改为持久化绑定。
- **空态**：App 内显示「暂无歌词」+ 搜索/导入/粘贴引导；锁屏卡与灵动岛（展开/紧凑/极简）显示歌名 +「暂无歌词」，不留空白。
