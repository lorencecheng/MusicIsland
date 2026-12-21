//
//  LyricsCoordinator.swift
//  MusicIsland · 主 App
//
//  编排层：把「系统播放器快照 → 歌词匹配 → 窗口构建 → Live Activity 推送」串成一条链。
//  推送节奏严格按 SPEC 4.5：只在切歌 / 播放状态变化 / 进度漂移 / 窗口将尽 /
//  歌词或主题变化时推送，其余时刻不动，避免触发系统更新限额。
//  所有推送在主线程串行，isPushing 防止重入。
//

import ActivityKit
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class LyricsCoordinator {

    // MARK: 依赖

    let monitor: NowPlayingMonitor
    let activityController: LiveActivityController
    let keepAlive: BackgroundKeepAlive
    private let provider: LRCLIBClient
    private let groupDefaults: UserDefaults?

    // MARK: 内部状态

    private var tickTask: Task<Void, Never>?
    private var lastTrackKey: String?
    private var lastState: LyricsActivityAttributes.ContentState?
    private var lastIsPlaying: Bool?
    private var lastLyricsFingerprint: String = ""
    /// 已为哪首歌补推过「刚拿到的封面」；防止封面因极端预算仍装不下时每个 tick 都触发推送。
    private var artworkRetryKey: String?
    private var currentActivityTrackKey: String?
    /// 最近一次已推送到 Live Activity 的歌词行下标（按显示口径跳过空行）；变化即推送。
    private var lastPushedLineIndex: Int?
    /// 最近一次推送时刻；后台保活时按心跳补推，确保锁屏不依赖本地 TimelineView。
    private var lastHeartbeatAt: Date = .distantPast
    /// 负一屏 / 桌面小组件最近一次写入快照的节流状态。
    private var lastWidgetLineText: String?
    private var lastWidgetTrackKey: String = ""
    private var lastWidgetArtworkCount: Int = -1
    private var lastWidgetArtworkFileName: String?
    private var lastWidgetIsPlaying: Bool?
    private var lastWidgetPublishAt: Date = .distantPast
    private var isPushing = false
    /// 锁屏刷新键（LiveActivityIntent）发出的进程内通知 token；nonisolated(unsafe) 供 deinit 注销。
    private nonisolated(unsafe) var refreshObserver: NSObjectProtocol?

    // MARK: UI 暴露状态

    /// 主按钮：是否已开启灵动岛歌词。
    var isActive: Bool = false

    /// 自动匹配 / 手动绑定的原始歌词（未叠加用户偏移与繁简转换）。
    private var baseLyrics: SyncedLyrics?

    /// 当前歌曲展示用歌词：已叠加每首歌的偏移校准与繁→简转换（App / 锁屏 / 灵动岛 / 车载共用）。
    var lyrics: SyncedLyrics? {
        get { processedLyrics(baseLyrics) }
        set { baseLyrics = newValue }
    }

    /// 每首歌的歌词偏移（秒，+ 表示歌词提前），±5s 内按 0.5s 步进，按「归一化歌名|歌手」持久化。
    var lyricOffset: TimeInterval = 0

    /// v1.6：繁 → 简转换开关，全端一致，持久化在 App Group（默认开启）。
    var simplifiedEnabled: Bool {
        get { groupDefaults?.object(forKey: MusicIslandConfig.simplifiedKey) as? Bool ?? true }
        set {
            groupDefaults?.set(newValue, forKey: MusicIslandConfig.simplifiedKey)
            guard isActive, let snapshot = monitor.snapshot, let current = lyrics else { return }
            Task { await push(snapshot: snapshot, lyrics: current, now: Date()) }
        }
    }

    /// 将原始歌词按当前「偏移 + 繁简」处理成展示态。
    private func processedLyrics(_ raw: SyncedLyrics?) -> SyncedLyrics? {
        guard var out = raw else { return nil }
        let simplify = simplifiedEnabled
        let userOffset = lyricOffset
        if userOffset == 0 && !simplify { return out }
        out.offset += userOffset
        if simplify {
            out.lines = out.lines.map { LyricLine(time: $0.time, text: ChineseScriptConverter.simplified($0.text)) }
            if let plain = out.plainText { out.plainText = ChineseScriptConverter.simplified(plain) }
            if let t = out.translations {
                var converted: [String: String] = [:]
                for (k, v) in t {
                    converted[ChineseScriptConverter.simplified(k)] = ChineseScriptConverter.simplified(v)
                }
                out.translations = converted
            }
        }
        return out
    }

    /// 微调当前歌曲的歌词偏移（±0.5s/次，±5s 封顶）；持久化并立刻重推 Live Activity。
    func adjustLyricOffset(by delta: TimeInterval) {
        let next = min(5, max(-5, ((lyricOffset + delta) * 10).rounded() / 10))
        guard next != lyricOffset else { return }
        lyricOffset = next
        persistOffset()
        repushAfterDisplayChange()
    }

    func resetLyricOffset() {
        guard lyricOffset != 0 else { return }
        lyricOffset = 0
        persistOffset()
        repushAfterDisplayChange()
    }

    private func persistOffset() {
        guard let snapshot = monitor.snapshot, !snapshot.isEmpty else { return }
        let key = MusicIslandConfig.lyricOffsetPrefix
            + Self.offsetIdentity(title: snapshot.title, artist: snapshot.artist)
        groupDefaults?.set(lyricOffset, forKey: key)
    }

    private static func offsetIdentity(title: String, artist: String) -> String {
        "\(TrackSnapshot.normalize(title))|\(TrackSnapshot.normalize(artist))"
    }

    private func storedOffset(for snapshot: TrackSnapshot) -> TimeInterval {
        let key = MusicIslandConfig.lyricOffsetPrefix
            + Self.offsetIdentity(title: snapshot.title, artist: snapshot.artist)
        let value = groupDefaults?.double(forKey: key) ?? 0
        return min(5, max(-5, value))
    }

    private func repushAfterDisplayChange() {
        guard isActive, let snapshot = monitor.snapshot, let current = lyrics else { return }
        Task { await push(snapshot: snapshot, lyrics: current, now: Date()) }
    }

    /// LRCLIB 最近一次请求状态文案，供设置页展示。
    var providerStatus: String = "空闲"

    /// 本地缓存的歌曲条数。
    var cachedSongCount: Int = 0

    /// v1.7.2：负一屏小组件桥接诊断（最近一次写入结果 + 候选 App Group 容器可用性），设置页诊断区展示。
    var widgetBridgeStatus: String = "尚未写入"

    /// 「搜索歌词」候选结果（多源聚合）。
    var searchResults: [LyricsSearchResult] = []

    /// 是否正在搜索候选。
    var isSearching: Bool = false

    /// 搜索状态文案。
    var searchStatus: String = ""

    /// 当前歌词来源的展示名（首页右上角）。
    var lyricsSourceLabel: String {
        guard let lyrics else { return "未匹配" }
        if !lyrics.isSynced { return lyrics.source == .manual ? "手动粘贴 · 纯文本" : "仅纯文本" }
        return Self.sourceName(lyrics.source)
    }

    static func sourceName(_ source: SyncedLyrics.Source) -> String {
        switch source {
        case .lrclib: return "LRCLIB"
        case .netease: return "网易云音乐"
        case .qq: return "QQ音乐"
        case .kugou: return "酷狗"
        case .manual: return "手动绑定"
        case .placeholder: return "未匹配"
        }
    }

    /// 当前选用的视觉风格（唯一主题 whiteGlass），持久化在 App Group UserDefaults。
    var theme: IslandTheme

    /// 歌词翻译开关（App 内译文副行 + 锁屏可选译文行），持久化在 App Group UserDefaults（默认开启）。
    var translationEnabled: Bool {
        get {
            if let stored = groupDefaults?.object(forKey: MusicIslandConfig.translationKey) as? Bool {
                return stored
            }
            return true
        }
        set {
            groupDefaults?.set(newValue, forKey: MusicIslandConfig.translationKey)
            if isActive, let snapshot = monitor.snapshot, let lyrics {
                Task { await push(snapshot: snapshot, lyrics: lyrics, now: Date()) }
            }
        }
    }

    /// 逐句译文原始缓存（key = 原文行）；对外 reading 时随繁简开关一起转换。
    private var baseTranslations: [String: String] = [:]

    /// 逐句译文缓存（展示态，key 与当前 lyrics.lines 文本一致）。
    var translations: [String: String] {
        get {
            guard simplifiedEnabled else { return baseTranslations }
            var converted: [String: String] = [:]
            for (k, v) in baseTranslations {
                converted[ChineseScriptConverter.simplified(k)] = ChineseScriptConverter.simplified(v)
            }
            return converted
        }
        set { baseTranslations = newValue }
    }

    /// 写入某一句的译文；若它正是当前句且活动进行中，立刻把译文随 ContentState 推到锁屏。
    func setTranslation(_ translated: String, for original: String) {
        guard !original.isEmpty, !translated.isEmpty, translations[original] != translated else { return }
        translations[original] = translated
        guard isActive, translationEnabled, let snapshot = monitor.snapshot, let lyrics else { return }
        let elapsed = snapshot.playbackElapsed(at: Date())
        guard currentLineText(lyrics: lyrics, elapsed: elapsed) == original else { return }
        Task { await push(snapshot: snapshot, lyrics: lyrics, now: Date()) }
    }

    /// 后台保活开关，转发给 BackgroundKeepAlive 持久化。
    var keepAliveEnabled: Bool {
        get { keepAlive.isEnabled }
        set { keepAlive.isEnabled = newValue }
    }

    /// 依赖注入：三个 @MainActor 类型不能写成默认参数表达式——
    /// 默认参数在 Swift 里属于「非隔离上下文」，而 @MainActor 的 init 只能在主线程隔离域里调用。
    /// 所以改为可选参数（默认 nil），在 @MainActor init 体内用 `??` 构造，效果与默认值相同。
    init(
        provider: LRCLIBClient = .shared,
        monitor: NowPlayingMonitor? = nil,
        activityController: LiveActivityController? = nil,
        keepAlive: BackgroundKeepAlive? = nil
    ) {
        self.provider = provider
        self.monitor = monitor ?? NowPlayingMonitor()
        self.activityController = activityController ?? LiveActivityController()
        self.keepAlive = keepAlive ?? BackgroundKeepAlive()
        self.groupDefaults = UserDefaults(suiteName: MusicIslandConfig.appGroupID)

        // 旧版本可能存过已下线的风格 rawValue（felt / mono / cine / glass）：识别失败一律回退到唯一主题
        //「苹果白色玻璃」，并把回退值写回，避免每次启动重复命中脏数据。
        let rawStored = groupDefaults?.string(forKey: MusicIslandConfig.themeDefaultsKey)
        let resolvedTheme = IslandTheme(stored: rawStored)
        self.theme = resolvedTheme
        if rawStored != resolvedTheme.rawValue {
            groupDefaults?.set(resolvedTheme.rawValue, forKey: MusicIslandConfig.themeDefaultsKey)
        }

        refreshCachedCount()
        registerRefreshObserver()
        startTicking()
    }

    deinit {
        if let refreshObserver {
            NotificationCenter.default.removeObserver(refreshObserver)
        }
    }

    // MARK: - 锁屏刷新键

    private func registerRefreshObserver() {
        refreshObserver = NotificationCenter.default.addObserver(
            forName: .musicIslandRefreshRequested,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.consumeRefreshRequest()
            }
        }
    }

    /// 消费锁屏刷新键写入的标记：重载当前曲目的歌词并重新锚定 Live Activity。
    /// 同时兼容「intent 在扩展进程执行、通知没送到 App」的情况——App 回到前台时再检查一次标记。
    func consumeRefreshRequest() {
        let group = groupDefaults
        let standard = UserDefaults.standard
        let requested = (group?.bool(forKey: MusicIslandConfig.refreshRequestKey) ?? false)
            || standard.bool(forKey: MusicIslandConfig.refreshRequestKey)
        guard requested else { return }
        group?.set(false, forKey: MusicIslandConfig.refreshRequestKey)
        standard.set(false, forKey: MusicIslandConfig.refreshRequestKey)
        // 先读到最新、正确的播放进度，再重载歌词；避免用旧快照（甚至旧的 0 读数）把锚点重置回 0。
        monitor.refreshNow()
        refreshMatch()
    }

    // MARK: - 主按钮

    func activate() {
        isActive = true
        keepAlive.start()
        refreshCachedCount()
        tickOnce()
    }

    func deactivate() {
        isActive = false
        keepAlive.stop()
        Task { await activityController.end() }
        lastState = nil
        lastIsPlaying = nil
        currentActivityTrackKey = nil
    }

    /// 场景回到前台时刷新一次快照；后台阶段保活继续维持会话。
    func handle(scenePhase: ScenePhase) {
        switch scenePhase {
        case .active:
            monitor.refreshNow()
            consumeRefreshRequest()
            forcePushNow()
        case .background, .inactive:
            break
        @unknown default:
            break
        }
    }

    // MARK: - 设置页动作

    /// 回到前台 / 亮屏解锁时立刻追帧：重读最新快照并强制 activity.update 一次。
    func forcePushNow() {
        guard isActive, let snapshot = monitor.snapshot, !snapshot.isEmpty, let current = lyrics else { return }
        lastPushedLineIndex = nil
        lastHeartbeatAt = .distantPast
        Task { await push(snapshot: snapshot, lyrics: current, now: Date()) }
    }

    /// 自动重新匹配：剔除本地自动缓存后强制走网络（手动绑定的歌词优先，不受影响）。
    func refreshMatch() {
        // v1.5：重载前先拉一次最新快照。真机上旧快照的 elapsed 可能是 0（进度读取失败），
        // 若不刷新就 push，会把正确的锚点重置回 0，锁屏/灵动岛再次从 0:00 起算。
        monitor.refreshNow()
        guard let snapshot = monitor.snapshot, !snapshot.isEmpty else { return }
        provider.removeCached(query: makeQuery(snapshot))
        lastTrackKey = nil
        lastState = nil
        Task { await loadLyrics(for: snapshot) }
    }

    /// 「搜索歌词」：用用户给的关键词（可改歌名/歌手）搜多源候选。
    func searchLyrics(title: String, artist: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else {
            searchStatus = "请先填写歌名"
            return
        }
        isSearching = true
        searchStatus = "正在搜索 LRCLIB / 网易云 / QQ 音乐 / 酷狗…"
        searchResults = []
        let duration = monitor.snapshot?.duration ?? 0
        Task { [weak self] in
            guard let self else { return }
            let results = await self.provider.searchCandidates(title: t, artist: a, duration: duration)
            self.searchResults = results
            self.isSearching = false
            self.searchStatus = results.isEmpty
                ? "四个源都没有可用的逐行歌词；可换个关键词，或手动粘贴 LRC / 导入 .lrc 文件。"
                : "找到 \(results.count) 个候选，点选即绑定到当前歌曲并记住。"
        }
    }

    /// 点选候选：绑定到当前歌曲（按歌名+歌手持久化，自动匹配不再覆盖）并立刻推送到锁屏 / 灵动岛。
    func applySearchResult(_ result: LyricsSearchResult) {
        guard let snapshot = monitor.snapshot, !snapshot.isEmpty else { return }
        provider.bind(lyrics: result.lyrics, query: makeQuery(snapshot))
        lyrics = result.lyrics
        if let t = result.lyrics.translations, !t.isEmpty {
            translations.merge(t) { _, new in new }
        }
        lastLyricsFingerprint = fingerprint(processedLyrics(result.lyrics) ?? result.lyrics)
        providerStatus = "已手动绑定 · \(result.source) · \(result.lyrics.lines.count) 行"
        refreshCachedCount()
        guard isActive else { return }
        Task { await push(snapshot: monitor.snapshot ?? snapshot, lyrics: result.lyrics, now: Date()) }
    }

    /// 手动粘贴 LRC 或纯文本，覆盖当前歌曲的缓存槽位。
    func pasteLyrics(_ text: String) {
        guard let snapshot = monitor.snapshot, !snapshot.isEmpty else { return }
        var manual = LRCParser.parse(text)
        manual.source = .manual
        provider.bind(lyrics: manual, query: makeQuery(snapshot))
        lyrics = manual
        lastLyricsFingerprint = fingerprint(processedLyrics(manual) ?? manual)
        providerStatus = "已使用手动粘贴歌词"
        guard isActive else { return }
        Task { await push(snapshot: snapshot, lyrics: manual, now: Date()) }
    }

    /// 清空全部歌词缓存。
    func clearCache() {
        provider.clearCache()
        refreshCachedCount()
        providerStatus = "缓存已清空"
    }

    /// 切换风格：写入 App Group 并立刻更新正在进行的活动。
    func selectTheme(_ theme: IslandTheme) {
        self.theme = theme
        groupDefaults?.set(theme.rawValue, forKey: MusicIslandConfig.themeDefaultsKey)
        guard isActive, let snapshot = monitor.snapshot, let lyrics else { return }
        Task { await push(snapshot: snapshot, lyrics: lyrics, now: Date()) }
    }

    /// 小组件 / 灵动岛 deep link 回到 App：立即重读进度并追帧一次。
    func handleDeepLink() {
        monitor.refreshNow()
        forcePushNow()
    }

    /// 把当前歌曲、封面文件名与后续歌词行的绝对切换时刻写入 App Group，
    /// 供负一屏 / 桌面小组件读取；按行变化 / 封面 / 播放状态 / 15s 节流写，避免频繁 reloadTimelines。
    /// v1.7.2：lyrics 允许为 nil（歌词还在匹配 / 无歌词时也落一份快照，小组件至少显示歌名歌手 + 明确空态）；
    /// 写入走 TodayWidgetStore 的多候选 App Group 镜像（签名 entitlements 改写 group 名也能读到）。
    private func publishWidgetIfNeeded(snapshot: TrackSnapshot, lyrics: SyncedLyrics?, now: Date) {
        let elapsed = snapshot.playbackElapsed(at: now)
        let currentText = lyrics.map { currentLineText(lyrics: $0, elapsed: elapsed) } ?? "暂无歌词"
        let artworkCount = snapshot.artworkData?.count ?? 0
        let lineChanged = currentText != lastWidgetLineText
        let trackChanged = snapshot.cacheKey != lastWidgetTrackKey
        let artChanged = artworkCount != lastWidgetArtworkCount
        let playChanged = snapshot.isPlaying != lastWidgetIsPlaying
        let firstPublish = lastWidgetPublishAt == .distantPast
        guard firstPublish || lineChanged || trackChanged || artChanged || playChanged
                || now.timeIntervalSince(lastWidgetPublishAt) >= 15 else { return }

        // 仅换歌或封面字节变化时才落盘封面（避免每句歌词都重写 300px JPEG）；无封面时置 nil。
        let artworkFileName: String?
        if trackChanged || artChanged || firstPublish || now.timeIntervalSince(lastWidgetPublishAt) >= 15 {
            lastWidgetArtworkFileName = ArtworkStore.save(jpegData: snapshot.artworkData, trackKey: snapshot.cacheKey)
        }
        artworkFileName = lastWidgetArtworkFileName
        var lines: [WidgetLyricLine] = []
        if let lyrics, lyrics.isSynced, let idx = displayLineIndex(lyrics: lyrics, elapsed: elapsed) {
            var cursor = idx
            while cursor < lyrics.lines.count && lines.count < 48 {
                let line = lyrics.lines[cursor]
                let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    let start = now.addingTimeInterval(line.time - lyrics.offset - elapsed)
                    lines.append(WidgetLyricLine(id: cursor, text: line.text, startDate: start))
                }
                cursor += 1
            }
        }
        let hasLyrics = (lyrics?.isSynced ?? false) && !(lyrics?.lines.isEmpty ?? true)
        let widgetSnapshot = TodayWidgetSnapshot(
            title: snapshot.title,
            artist: snapshot.artist,
            artworkFileName: artworkFileName,
            duration: snapshot.duration.isFinite ? max(0, snapshot.duration) : 0,
            anchorElapsed: elapsed.isFinite ? max(0, elapsed) : 0,
            anchorDate: now,
            isPlaying: snapshot.isPlaying,
            hasLyrics: hasLyrics,
            lines: lines,
            updatedAt: now
        )
        let writtenGroups = TodayWidgetStore.save(widgetSnapshot)
        let writtenText = writtenGroups.isEmpty ? "写入失败（无可用 App Group 容器）" : writtenGroups
        widgetBridgeStatus = "写入 \(Self.bridgeClock.string(from: now)) → \(writtenText)\n候选：\(TodayWidgetStore.bridgeDiagnostic())"
        lastWidgetLineText = currentText
        lastWidgetTrackKey = snapshot.cacheKey
        lastWidgetArtworkCount = artworkCount
        lastWidgetIsPlaying = snapshot.isPlaying
        lastWidgetPublishAt = now
    }

    private static let bridgeClock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    // MARK: - 轮询与决策

    private func startTicking() {
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.tickOnce()
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    private func tickOnce() {
        guard let snapshot = monitor.snapshot, !snapshot.isEmpty else { return }
        let key = snapshot.cacheKey

        // 歌词加载与活动开启解耦：只要拿到快照就按 cacheKey 变化拉歌词，
        // 供首页歌词预览与画廊使用；Live Activity 的推送仍由 isActive 约束。
        if key != lastTrackKey {
            lastTrackKey = key
            lastPushedLineIndex = nil
            lastHeartbeatAt = .distantPast
            lyricOffset = storedOffset(for: snapshot)
            Task { await loadLyrics(for: snapshot) }
        }

        // 负一屏 / 桌面小组件：即使未开启实时活动或歌词尚未匹配，也把当前歌曲与歌词快照写入 App Group。
        publishWidgetIfNeeded(snapshot: snapshot, lyrics: lyrics, now: Date())
        guard isActive else { return }
        // 静音音频保活被系统中断后自愈：每次 tick 检查，停了就重新激活并播放。
        keepAlive.ensureRunning()
        guard let current = lyrics else { return }
        guard shouldPush(snapshot: snapshot, lyrics: current, now: Date()) else { return }
        Task { await push(snapshot: snapshot, lyrics: current, now: Date()) }
    }

    /// 五条推送触发条件，任一命中即返回 true；都不命中本次不推送。
    private func shouldPush(
        snapshot: TrackSnapshot,
        lyrics: SyncedLyrics,
        now: Date
    ) -> Bool {
        guard let state = lastState else { return true }

        if snapshot.isPlaying != lastIsPlaying {
            return true
        }
        let drift = abs(snapshot.elapsed - state.elapsed(at: now))
        if drift > 2.0 {
            return true
        }
        // v1.7 P0：真机确认 Live Activity 在锁屏/黑屏下不会执行 TimelineView，
        // 歌词必须由 App 主动推送。当前行变化立即推；播放中每 2.5s 心跳补推一次（对齐锚点 + 自愈）。
        let elapsedNow = snapshot.playbackElapsed(at: now)
        if displayLineIndex(lyrics: lyrics, elapsed: elapsedNow) != lastPushedLineIndex {
            return true
        }
        let heartbeat: TimeInterval = snapshot.isPlaying ? 2.5 : 20.0
        if now.timeIntervalSince(lastHeartbeatAt) >= heartbeat {
            return true
        }
        // 窗口将尽：v1.4 窗口已扩到 48 行（通常覆盖到歌尾），只有当前行真的推进到窗口末段
        // （距队尾不足 3 行）才重建；正常整首歌不再中途推送，把系统更新额度留给切歌 / 暂停 / 拖动。
        if let index = state.windowIndex(at: now),
           index >= LyricWindowBuilder.refreshThreshold,
           index >= state.window.count - 3 {
            return true
        }
        if fingerprint(lyrics) != lastLyricsFingerprint {
            return true
        }
        if state.theme != theme {
            return true
        }
        // 当前句译文与已下发的不一致（刚译好 / 关掉翻译）→ 推送一次
        let currentLineText = currentLineText(lyrics: lyrics, elapsed: snapshot.playbackElapsed(at: now))
        let wantedTranslation = translationEnabled ? translations[currentLineText] : nil
        if state.translation != wantedTranslation {
            return true
        }
        // 封面后到（系统源刚拿到 / iTunes·网易云兜底刚下载完）：已下发状态没有内嵌封面 → 推送一次。
        // 以「曲目 + 封面数据指纹」去重，换封面后仍可再次补推，不会因一次性标记被永久卡死。
        if let artwork = snapshot.artworkData, !artwork.isEmpty, state.artworkData == nil {
            let signature = "\(snapshot.cacheKey)|\(artwork.count)|\(artwork.prefix(12).base64EncodedString())"
            if artworkRetryKey != signature {
                artworkRetryKey = signature
                return true
            }
        }
        return false
    }

    /// 给定进度对应的一句歌词原文（跳过空行：先回退、再向前找）。
    private func currentLineText(lyrics: SyncedLyrics, elapsed: TimeInterval) -> String {
        let lines = lyrics.lines
        guard !lines.isEmpty else { return "" }
        var index = lyrics.index(at: elapsed) ?? 0
        func blank(_ i: Int) -> Bool {
            lines[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if !blank(index) { return lines[index].text }
        var back = index - 1
        while back >= 0 {
            if !blank(back) { return lines[back].text }
            back -= 1
        }
        while index < lines.count {
            if !blank(index) { return lines[index].text }
            index += 1
        }
        return ""
    }

    /// 当前应显示的歌词行下标（跳过空行：回退优先、再向前）；无歌词返回 nil。
    private func displayLineIndex(lyrics: SyncedLyrics, elapsed: TimeInterval) -> Int? {
        let lines = lyrics.lines
        guard !lines.isEmpty else { return nil }
        var index = lyrics.index(at: elapsed) ?? 0
        func blank(_ i: Int) -> Bool {
            lines[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if !blank(index) { return index }
        var back = index - 1
        while back >= 0 {
            if !blank(back) { return back }
            back -= 1
        }
        while index < lines.count {
            if !blank(index) { return index }
            index += 1
        }
        return nil
    }

    private func push(
        snapshot: TrackSnapshot,
        lyrics: SyncedLyrics,
        now: Date
    ) async {
        // 防重入：上一次推送尚未完成时，本次决策结果丢弃，等下一个 tick 再评估。
        guard !isPushing else { return }
        isPushing = true
        defer { isPushing = false }

        // v1.7 P0：任何进入推送通道的歌词（自动匹配 / 候选绑定 / 手动粘贴 / 缓存）都先统一
        // 走「偏移 + 繁简」处理层；否则推送的是原始混排词，而 UI 显示的是处理态，锁屏会残留繁体。
        let lyrics = processedLyrics(lyrics) ?? lyrics

        // v1.7 P0：任何 await 网络返回后都不能复用旧快照。push 前同步重读一次最新读数，
        // 再以同一个 anchorDate 计算 elapsedAtAnchor，保证 (anchorDate, anchorElapsed) 同一时点。
        monitor.refreshNow()
        let anchorDate = Date()
        guard let latest = monitor.snapshot,
              !latest.isEmpty,
              latest.cacheKey == snapshot.cacheKey else { return }
        let elapsedAtAnchor = latest.playbackElapsed(at: anchorDate)
        let state = makeState(snapshot: latest, lyrics: lyrics, now: anchorDate)

        if currentActivityTrackKey != latest.cacheKey {
            await activityController.end()
            await activityController.start(trackKey: latest.cacheKey, state: state)
            currentActivityTrackKey = latest.cacheKey
        } else {
            await activityController.update(state: state)
        }

        lastState = state
        lastIsPlaying = latest.isPlaying
        lastPushedLineIndex = displayLineIndex(lyrics: lyrics, elapsed: elapsedAtAnchor)
        lastLyricsFingerprint = fingerprint(lyrics)
        lastHeartbeatAt = anchorDate
    }

    // MARK: - 歌词加载

    private func loadLyrics(for snapshot: TrackSnapshot) async {
        providerStatus = "匹配中…"
        let query = makeQuery(snapshot)
        do {
            let matched = try await provider.fetch(query: query)
            lyrics = matched
            if let t = matched.translations, !t.isEmpty {
                // 网易云 tlyric 译文直接并入，无需等待 Apple Translation
                translations.merge(t) { _, new in new }
            }
            lastLyricsFingerprint = fingerprint(processedLyrics(matched) ?? matched)
            if matched.isSynced && !matched.lines.isEmpty {
                providerStatus = "已匹配逐行歌词 · \(matched.lines.count) 行 · \(Self.sourceName(matched.source))"
            } else {
                providerStatus = "纯文本歌词 · 无法跟随"
            }
            refreshCachedCount()

            // 活动推送统一走 push 通道（受 isPushing 防重入保护），不在此直连 Activity。
            // 注意：fetch 可能耗时数秒，push 内部会用 monitor 的最新读数 + 外推到当前时刻重新对齐锚点。
            guard isActive else { return }
            await push(snapshot: monitor.snapshot ?? snapshot, lyrics: matched, now: Date())
        } catch {
            lyrics = SyncedLyrics.placeholder
            lastLyricsFingerprint = fingerprint(.placeholder)
            providerStatus = error.localizedDescription
        }
    }

    // MARK: - 状态组装

    private func makeState(
        snapshot: TrackSnapshot,
        lyrics: SyncedLyrics,
        now: Date
    ) -> LyricsActivityAttributes.ContentState {
        let artworkFileName = ArtworkStore.save(
            jpegData: snapshot.artworkData,
            trackKey: snapshot.cacheKey
        )
        // 锚点时刻的播放进度 = 快照读数 + 读数之后经过的播放时间（暂停则为 0）。
        // 这样 anchorElapsed 与 anchorDate 描述的是同一瞬间，Widget 的本地时间轴从正确相位起算。
        let elapsedAtAnchor = snapshot.playbackElapsed(at: now)
        let built = LyricWindowBuilder.build(
            lyrics: lyrics,
            elapsed: elapsedAtAnchor,
            now: now
        )
        let currentText = currentLineText(lyrics: lyrics, elapsed: elapsedAtAnchor)
        let currentTranslation = translationEnabled ? translations[currentText] : nil
        var state = LyricsActivityAttributes.ContentState(
            title: snapshot.title,
            artist: snapshot.artist,
            artworkFileName: artworkFileName,
            artworkData: nil,
            isPlaying: snapshot.isPlaying,
            theme: theme,
            duration: snapshot.duration,
            anchorElapsed: elapsedAtAnchor,
            anchorDate: now,
            window: built.window,
            firstLineIndex: built.firstIndex,
            hasSyncedLyrics: lyrics.isSynced && !lyrics.lines.isEmpty,
            translation: currentTranslation
        )
        // ActivityKit 硬上限 4KB（编码后整包必须 < 4096 字节）。v1.5：预算 3800 留足余量，
        // 且**优先保封面**——旧逻辑先塞 1400B 封面再整包量超就丢封面，长歌词下必然丢图。
        // 新顺序：① 文字本身超预算才裁窗口尾部（至少留 6 行）；② 在剩余预算内从大到小挑内嵌封面；
        // ③ 极端情况（超长译文）再裁窗口；④ 仍超才丢封面兜底。
        func encodedSize(_ value: LyricsActivityAttributes.ContentState) -> Int {
            (try? JSONEncoder().encode(value))?.count ?? 0
        }
        let budget = 3800
        // 先给封面预留约 700B：长歌词窗口不能把封面挤掉（锁屏卡片只显示 3 行，窗口够用即可）。
        while state.window.count > 4 && encodedSize(state) > budget - 700 {
            state.window.removeLast()
        }
        for candidate in ArtworkStore.inlineThumbnailCandidates(from: snapshot.artworkData) {
            state.artworkData = candidate
            if encodedSize(state) <= budget { break }
            state.artworkData = nil
        }
        while state.window.count > 3 && encodedSize(state) > budget {
            state.window.removeLast()
        }
        if encodedSize(state) > budget {
            state.artworkData = nil
        }
        return state
    }

    // MARK: - 工具

    private func makeQuery(_ snapshot: TrackSnapshot) -> LyricsQuery {
        LyricsQuery(
            title: snapshot.title,
            artist: snapshot.artist,
            album: snapshot.album,
            duration: snapshot.duration
        )
    }

    private func refreshCachedCount() {
        cachedSongCount = provider.cachedSongCount()
    }

    /// 歌词指纹：来源、行数、首行文本、偏移、纯文本任一变化即视为新歌词。
    private func fingerprint(_ lyrics: SyncedLyrics) -> String {
        let first = lyrics.lines.first?.text ?? ""
        let plain = lyrics.plainText ?? ""
        let translations = lyrics.translations?.count ?? 0
        return "\(lyrics.source.rawValue)|\(lyrics.lines.count)|\(first)|\(lyrics.offset)|\(plain)|\(translations)|\(lyricOffset)|\(simplifiedEnabled)"
    }
}
