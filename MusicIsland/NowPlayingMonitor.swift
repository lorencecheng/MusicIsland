//
//  NowPlayingMonitor.swift
//  MusicIsland · 主 App
//
//  读取系统 Apple Music / 音乐 App 的当前播放信息。
//
//  v1.5 P0 修复：`MPMusicPlayerController.systemMusicPlayer.currentPlaybackTime`
//  在 iOS 26/27 上可能返回 0 或停在上一次读数。现在改为「多源进度解析」：
//    1) MediaRemote 系统正在播放信息（每秒主动轮询；elapsed + rate × (now - timestamp)）；
//    2) currentPlaybackTime（公开 API，> 0.5s 且未冻结时可用）；
//    3) MPNowPlayingInfoCenter.nowPlayingInfo 的 ElapsedPlaybackTime + PlaybackRate；
//    4) 连续性锚点（同一首歌上一次可信读数 + 墙钟外推，持久化到 UserDefaults）。
//
//  v1.6 真机反馈修复：App 在后台 / 锁屏时 currentPlaybackTime 会「冻」在最后一次前台读数
//  （截图：Apple Music 3:05，卡片停在 2:13 不动）。旧实现只在前台读得到 player 值，且冻结检测
//  依赖的连续性锚点会被冻结值自己覆盖，永远追不上；MediaRemote 又因为 player 有值而从不轮询。
//  现在改为：
//    · 每次 tick 都对比原始读数是否变化；读数不变但墙钟在走 → 用连续性锚点补间，绝不拿冻结值重锚；
//    · MediaRemote 无论公开源是否可用，都每秒查询一次，作为后台进度与播放/暂停状态的权威来源；
//    · 播放状态综合 MediaRemote rate、原始读数是否在推进、player.playbackState 判断；
//    · 设置页「播放进度诊断」显示当前采用来源、是否冻结、MediaRemote 是否可用。
//
//  封面：nowPlayingItem.artwork → nowPlayingInfo 的 Artwork → MediaRemote ArtworkData
//  → iTunes Search API（按歌名歌手查 300px 封面）。
//

import Foundation
import MediaPlayer
import Observation
import UIKit
import Darwin

@MainActor
@Observable
final class NowPlayingMonitor {

    /// 当前播放快照；没有正在播放的曲目时为 nil，UI 据此展示引导文案。
    var snapshot: TrackSnapshot?

    /// 媒体库权限被拒绝或受限时置 true，UI 提示用户前往系统设置开启。
    var authorizationDenied: Bool = false

    /// 进度解析诊断（设置页展示）：最近一次采用的数据源与各路原始读数，便于真机核对。
    var progressDiagnostic: String = "等待播放"

    private let player = MPMusicPlayerController.systemMusicPlayer
    private var pollTask: Task<Void, Never>?
    /// 通知观察者 token。deinit 属于非隔离上下文，用 nonisolated(unsafe) 开放释放路径的只读注销。
    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []

    // MARK: 进度连续性锚点（持久化，防重置为 0）

    private struct PositionAnchor {
        var trackKey: String
        var elapsed: TimeInterval
        var capturedAt: Date
        var isPlaying: Bool
    }

    private static let anchorDefaultsKey = "musicisland.positionAnchor.v2"
    private var lastAnchor: PositionAnchor?
    private var lastPersistAt: Date = .distantPast
    /// 上一次读到的 currentPlaybackTime 原始值。
    private var previousRawPlayerTime: TimeInterval?
    /// 原始 currentPlaybackTime 最近一次真正发生变化的时刻。
    private var lastRawChangeAt: Date = .distantPast
    /// 最近一次 MediaRemote 查询备注（诊断用）。
    private var remoteFetchNote: String = "等待"
    /// nowPlayingInfo 基线：同一首歌、同一原始 elapsed 时用首次观测时间外推。
    private var infoBaseline: (trackKey: String, value: Double, rate: Double, observedAt: Date)?

    // MARK: MediaRemote 兜底

    private struct RemoteSample {
        var title: String
        var elapsed: Double
        var rate: Double
        var duration: Double?
        var timestamp: Date?
        var receivedAt: Date
        var artworkData: Data?
    }

    private var remoteSample: RemoteSample?
    private var remoteFetchInFlight = false
    private var lastRemoteFetchAt: Date = .distantPast

    // MARK: 外部封面兜底

    private var fetchedArtwork: [String: Data] = [:]
    private var artworkFetchKeys: Set<String> = []

    init() {
        // 不调用 beginGeneratingPlaybackNotifications，下面两条状态变更通知根本不会投递。
        player.beginGeneratingPlaybackNotifications()
        restoreAnchor()
        registerChangeObservers()
        checkAuthorization()
        startPolling()
        refreshNow()
    }

    deinit {
        // 对象销毁后必须注销通知与停止轮询，避免悬挂回调访问已释放的上下文。
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        player.endGeneratingPlaybackNotifications()
    }

    /// 供 Coordinator 在场景回到前台时主动拉一次最新状态。
    func refreshNow() {
        refresh()
    }

    // MARK: - 轮询

    private func startPolling() {
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    private func registerChangeObservers() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            .MPMusicPlayerControllerNowPlayingItemDidChange,
            .MPMusicPlayerControllerPlaybackStateDidChange
        ]
        for name in names {
            let observer = center.addObserver(
                forName: name,
                object: player,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
            observers.append(observer)
        }
    }

    // MARK: - 权限

    private func checkAuthorization() {
        let status = MPMediaLibrary.authorizationStatus()
        authorizationDenied = (status == .denied || status == .restricted)
        guard status == .notDetermined else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            MPMediaLibrary.requestAuthorization { status in
                Task { @MainActor in
                    self.authorizationDenied = (status == .denied || status == .restricted)
                }
            }
        }
    }

    // MARK: - 快照读取

    private func refresh() {
        let now = Date()
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo

        guard let item = player.nowPlayingItem else {
            snapshot = nil
            scheduleRemoteFetch(now: now)
            progressDiagnostic = "等待播放（player 无曲目；MediaRemote=\(remoteStatusText(now: now))）"
            return
        }

        let title = item.title ?? (info?[MPMediaItemPropertyTitle] as? String) ?? ""
        let artist = item.artist ?? (info?[MPMediaItemPropertyArtist] as? String) ?? ""
        let album = item.albumTitle ?? (info?[MPMediaItemPropertyAlbumTitle] as? String) ?? ""

        var duration = item.playbackDuration
        if !(duration > 0), let infoDuration = number(info?[MPMediaItemPropertyPlaybackDuration]), infoDuration > 0 {
            duration = infoDuration
        }

        let musicState = player.playbackState
        let infoPlaybackState = MPNowPlayingInfoCenter.default().playbackState

        let trackKey = TrackSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: duration
        ).cacheKey

        // ── 各路原始读数 ──────────────────────────────────────────────
        let rawPlayerTime = player.currentPlaybackTime
        let rawTime = rawPlayerTime.isFinite ? rawPlayerTime : 0

        let rawChanged: Bool = {
            guard let prev = previousRawPlayerTime else { return true }
            return abs(prev - rawTime) >= 0.05
        }()
        if rawChanged && rawTime > 0.5 { lastRawChangeAt = now }
        let rawRepeated: Bool = {
            guard let prev = previousRawPlayerTime else { return false }
            return abs(prev - rawTime) < 0.05
        }()
        let rawAdvanced: Bool = {
            guard let prev = previousRawPlayerTime, prev > 0.5, rawTime > 0.5 else { return false }
            return rawTime - prev > 0.15
        }()

        let infoElapsed = number(info?[MPNowPlayingInfoPropertyElapsedPlaybackTime])
        let infoProgress = number(info?[MPNowPlayingInfoPropertyPlaybackProgress])
        let infoRate = number(info?[MPNowPlayingInfoPropertyPlaybackRate])
            ?? number(info?[MPNowPlayingInfoPropertyDefaultPlaybackRate])
        let infoRefDate = dateValue(info?["MPNowPlayingInfoPropertyCurrentPlaybackDate"])

        // ── MediaRemote 样本状态 ────────────────────────────────────
        let remoteFresh = remoteSample.map { now.timeIntervalSince($0.receivedAt) <= 3.0 } ?? false
        let remoteTitleMatch: Bool = {
            guard let s = remoteSample else { return false }
            return !s.title.isEmpty && matchesTitle(s.title, title)
        }()
        let remoteUsable = remoteFresh && remoteTitleMatch
        let remoteRate = remoteSample?.rate ?? 0
        let remoteDerived = resolveRemoteDerived(title: title, now: now)

        // ── 播放状态 ────────────────────────────────────────────────
        // 三路佐证，任一为真即认为在播放：
        // ① MediaRemote 的 rate > 0（系统正在播放状态的直接读数，后台也有效）；
        // ② 原始 currentPlaybackTime 在推进（哪怕 playbackState 说谎）；
        // ③ player.playbackState == .playing / seeking（.stopped 时用系统 now playing 状态兜底）。
        let stateSaysPlaying = musicState == .playing
            || musicState == .seekingForward
            || musicState == .seekingBackward
        let infoFallbackPlaying = musicState == .stopped && infoPlaybackState == .playing
        let remoteSaysPlaying = remoteUsable && remoteRate > 0.01
        // 显式暂停证据：player.playbackState == .paused/.interrupted，或 MediaRemote 明确 rate=0。
        // 注意：后台时 playbackState 可能是 .stopped（不可靠），不能当暂停；靠 rawStalled 兜底判播放。
        let explicitPause = musicState == .paused
            || musicState == .interrupted
            || (remoteUsable && remoteRate <= 0.01)
        // 后台 currentPlaybackTime 停住但墙钟在走：视作仍在播放，由连续性锚点续推，避免整卡冻结。
        let rawStalled = !explicitPause && rawTime > 0.5 && rawRepeated
            && now.timeIntervalSince(lastRawChangeAt) > 1.5
        let isPlaying = remoteSaysPlaying || rawAdvanced || stateSaysPlaying || rawStalled || infoFallbackPlaying

        let infoDerived = resolveInfoDerived(
            elapsed: infoElapsed,
            progress: infoProgress,
            rate: infoRate,
            refDate: infoRefDate,
            trackKey: trackKey,
            duration: duration,
            isPlaying: isPlaying,
            now: now
        )

        let continuity: Double? = {
            guard let anchor = lastAnchor, anchor.trackKey == trackKey else { return nil }
            let delta = anchor.isPlaying ? max(0, now.timeIntervalSince(anchor.capturedAt)) : 0
            return anchor.elapsed + delta
        }()

        // 「冻结」：原始读数与上次完全相同，但墙钟已走过 >1.5s（后台时 currentPlaybackTime 会停住）。
        let rawFrozen: Bool = {
            guard rawStalled, rawTime > 0.5, rawRepeated else { return false }
            return now.timeIntervalSince(lastRawChangeAt) > 1.5
        }()
        // 「补间」：原始读数暂时没变（正常量化 0.5~1s，或后台冻结），但连续性锚点已在往前走 → 用锚点推进，不重置。
        let rawInterleave: Bool = {
            guard isPlaying, rawTime > 0.5, rawRepeated, let c = continuity else { return false }
            return c - rawTime > 0.35
        }()

        // ── 选择读数 ────────────────────────────────────────────────
        // 优先级：MediaRemote（系统权威，前后台一致）→ player（未冻结/未补间）→ 连续性锚点（冻结时继续走）
        // → nowPlayingInfo → 连续性锚点 → 起点兜底。
        var elapsed: Double
        var source: String

        if remoteUsable, let rd = remoteDerived, rd > 0.5, isPlausible(rd, duration: duration) {
            elapsed = rd
            source = "MediaRemote"
        } else if rawTime > 0.5, isPlausible(rawTime, duration: duration), !rawFrozen, !rawInterleave {
            elapsed = rawTime
            source = "player.currentPlaybackTime"
        } else if let c = continuity, isPlaying, rawFrozen || rawInterleave,
                  c > 0.5, isPlausible(c, duration: duration) {
            elapsed = c
            source = rawFrozen ? "连续性锚点(player冻结)" : "连续性锚点(补间)"
        } else if let id = infoDerived, id > 0.5, isPlausible(id, duration: duration) {
            elapsed = id
            source = "nowPlayingInfo"
        } else if let c = continuity, c > 0.5, isPlausible(c, duration: duration) {
            elapsed = c
            source = "连续性锚点"
        } else if rawTime > 0.5, isPlausible(rawTime, duration: duration) {
            elapsed = rawTime
            source = "player.currentPlaybackTime(起点)"
        } else if let id = infoDerived, isPlausible(id, duration: duration) {
            elapsed = id
            source = "nowPlayingInfo(起点)"
        } else if let rd = remoteDerived, isPlausible(rd, duration: duration) {
            elapsed = rd
            source = "MediaRemote(起点)"
        } else {
            elapsed = 0
            source = "无可用读数"
        }

        if duration > 0 {
            elapsed = min(max(0, elapsed), duration)
        } else {
            elapsed = max(0, elapsed)
        }

        previousRawPlayerTime = rawPlayerTime.isFinite ? rawPlayerTime : nil
        lastAnchor = PositionAnchor(trackKey: trackKey, elapsed: elapsed, capturedAt: now, isPlaying: isPlaying)
        persistAnchorIfNeeded(now: now)

        // v1.6：无论公开源是否可用都每秒问一次 MediaRemote。
        // 前台用它校验 player 读数，后台 player 冻结时靠它拿真实进度与播放/暂停状态。
        scheduleRemoteFetch(now: now)

        // ── 封面多源兜底 ───────────────────────────────────────────
        keepOnlyArtwork(for: trackKey)
        var artwork = artworkFromItem(item)
            ?? artworkFromNowPlayingInfo(info)
        if artwork == nil { artwork = remoteSample.flatMap { matchesTitle($0.title, title) ? $0.artworkData : nil } }
        if artwork == nil { artwork = fetchedArtwork[trackKey] }
        if artwork == nil && !title.isEmpty {
            requestExternalArtwork(title: title, artist: artist, trackKey: trackKey)
        }

        progressDiagnostic = makeDiagnostic(
            source: source,
            elapsed: elapsed,
            rawPlayerTime: rawPlayerTime,
            rawFrozen: rawFrozen,
            musicState: musicState,
            isPlaying: isPlaying,
            infoElapsed: infoElapsed,
            infoRate: infoRate,
            infoDerived: infoDerived,
            infoTitleSeen: info?[MPMediaItemPropertyTitle] != nil,
            remoteDerived: remoteDerived,
            remoteRate: remoteRate,
            remoteFresh: remoteFresh,
            remoteTitleMatch: remoteTitleMatch,
            continuity: continuity
        )

        snapshot = TrackSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            elapsed: elapsed,
            isPlaying: isPlaying,
            artworkData: artwork,
            capturedAt: now
        )
    }

    // MARK: - 进度解析

    private func isPlausible(_ value: Double, duration: TimeInterval) -> Bool {
        guard value.isFinite, value >= 0 else { return false }
        if duration > 0, value > duration + 2.0 { return false }
        return true
    }

    /// nowPlayingInfo 进度 → 此刻秒数。
    /// 有 CurrentPlaybackDate 时按「elapsed + rate × (now - date)」外推；
    /// 没有时以首次观测为基线外推（same value & rate 视为同一份静态快照）。
    private func resolveInfoDerived(
        elapsed: Double?,
        progress: Double?,
        rate: Double?,
        refDate: Date?,
        trackKey: String,
        duration: TimeInterval,
        isPlaying: Bool,
        now: Date
    ) -> Double? {
        var base = elapsed
        if base == nil, let progress, progress > 0, progress <= 1, duration > 0 {
            base = progress * duration
        }
        guard let base, base.isFinite, base >= 0 else { return nil }
        let resolvedRate: Double = {
            if let rate, rate.isFinite, rate >= 0 { return rate }
            return isPlaying ? 1.0 : 0.0
        }()
        if let refDate {
            let delta = now.timeIntervalSince(refDate)
            if delta >= -5, delta <= 43_200 {
                return base + resolvedRate * delta
            }
        }
        if let b = infoBaseline,
           b.trackKey == trackKey,
           abs(b.value - base) < 0.05,
           abs(b.rate - resolvedRate) < 0.01 {
            let delta = max(0, now.timeIntervalSince(b.observedAt))
            return base + resolvedRate * delta
        }
        infoBaseline = (trackKey, base, resolvedRate, now)
        return base
    }

    private func resolveRemoteDerived(title: String, now: Date) -> Double? {
        guard let sample = remoteSample, !sample.title.isEmpty, matchesTitle(sample.title, title) else { return nil }
        let rate = sample.rate.isFinite ? max(0, sample.rate) : 0
        if let ts = sample.timestamp {
            let delta = now.timeIntervalSince(ts)
            if delta >= -5, delta <= 43_200 {
                return sample.elapsed + rate * delta
            }
        }
        let delta = max(0, now.timeIntervalSince(sample.receivedAt))
        return sample.elapsed + rate * delta
    }

    private func matchesTitle(_ remoteTitle: String, _ localTitle: String) -> Bool {
        let a = TrackSnapshot.normalize(remoteTitle)
        let b = TrackSnapshot.normalize(localTitle)
        if a.isEmpty || b.isEmpty { return false }
        return a == b || a.contains(b) || b.contains(a)
    }

    private func stateText(_ state: MPMusicPlaybackState) -> String {
        switch state {
        case .stopped: return "stopped"
        case .playing: return "playing"
        case .paused: return "paused"
        case .interrupted: return "interrupted"
        case .seekingForward: return "seekingF"
        case .seekingBackward: return "seekingB"
        @unknown default: return "unknown"
        }
    }

    private func remoteStatusText(now: Date) -> String {
        if !MediaRemoteProbe.shared.isAvailable { return "符号不可用" }
        if remoteFetchInFlight { return "查询中" }
        if let s = remoteSample {
            return now.timeIntervalSince(s.receivedAt) <= 3.0 ? "ok" : "旧样本"
        }
        return "无返回(\(remoteFetchNote))"
    }

    private func makeDiagnostic(
        source: String,
        elapsed: Double,
        rawPlayerTime: Double,
        rawFrozen: Bool,
        musicState: MPMusicPlaybackState,
        isPlaying: Bool,
        infoElapsed: Double?,
        infoRate: Double?,
        infoDerived: Double?,
        infoTitleSeen: Bool,
        remoteDerived: Double?,
        remoteRate: Double,
        remoteFresh: Bool,
        remoteTitleMatch: Bool,
        continuity: Double?
    ) -> String {
        func f(_ v: Double?) -> String {
            guard let v, v.isFinite else { return "—" }
            return String(format: "%.1f", v)
        }
        var lines: [String] = []
        lines.append("采用 \(source) → \(f(elapsed))s")
        lines.append("player=\(f(rawPlayerTime))\(rawFrozen ? "[冻结]" : "") · 状态=\(stateText(musicState)) · playing=\(isPlaying ? "1" : "0")")
        let infoPart = infoTitleSeen ? "info=\(f(infoElapsed))" : "info=空"
        lines.append("\(infoPart) · rate=\(f(infoRate)) · info推算=\(f(infoDerived))")
        let remoteText: String
        if let remoteDerived, remoteTitleMatch {
            remoteText = "\(f(remoteDerived))(rate=\(String(format: "%.2f", remoteRate))\(remoteFresh ? "" : ",旧"))"
        } else if !MediaRemoteProbe.shared.isAvailable {
            remoteText = "不可用(无符号)"
        } else if remoteTitleMatch {
            remoteText = "无推算"
        } else if remoteFetchInFlight {
            remoteText = "查询中"
        } else if remoteSample != nil {
            remoteText = "标题不符"
        } else {
            remoteText = "无返回"
        }
        lines.append("MediaRemote=\(remoteText) · 锚点续推=\(f(continuity))")
        return lines.joined(separator: "\n")
    }

    private func scheduleRemoteFetch(now: Date) {
        guard !remoteFetchInFlight, now.timeIntervalSince(lastRemoteFetchAt) >= 1.0 else { return }
        lastRemoteFetchAt = now
        guard MediaRemoteProbe.shared.isAvailable else {
            remoteFetchNote = "symbol-missing"
            return
        }
        remoteFetchInFlight = true
        MediaRemoteProbe.shared.fetch { [weak self] sample in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.remoteFetchInFlight = false
                if let sample {
                    self.remoteSample = RemoteSample(
                        title: sample.title,
                        elapsed: sample.elapsed,
                        rate: sample.rate,
                        duration: sample.duration,
                        timestamp: sample.timestamp,
                        receivedAt: Date(),
                        artworkData: sample.artworkData
                    )
                    self.remoteFetchNote = "ok"
                } else {
                    self.remoteFetchNote = "nil"
                }
                self.refresh()
            }
        }
    }

    // MARK: - 连续性锚点持久化

    private func restoreAnchor() {
        guard let stored = UserDefaults.standard.dictionary(forKey: Self.anchorDefaultsKey),
              let key = stored["trackKey"] as? String,
              let elapsed = stored["elapsed"] as? Double,
              let stamp = stored["capturedAt"] as? Double,
              let playing = stored["isPlaying"] as? Bool else { return }
        lastAnchor = PositionAnchor(
            trackKey: key,
            elapsed: elapsed,
            capturedAt: Date(timeIntervalSince1970: stamp),
            isPlaying: playing
        )
    }

    private func persistAnchorIfNeeded(now: Date) {
        guard let anchor = lastAnchor else { return }
        guard now.timeIntervalSince(lastPersistAt) >= 1.0 else { return }
        lastPersistAt = now
        UserDefaults.standard.set([
            "trackKey": anchor.trackKey,
            "elapsed": anchor.elapsed,
            "capturedAt": anchor.capturedAt.timeIntervalSince1970,
            "isPlaying": anchor.isPlaying
        ], forKey: Self.anchorDefaultsKey)
    }

    // MARK: - 封面

    /// 封面只取 300pt 以内的缩略图，避免把全尺寸封面读进内存；JPEG 压缩交给下游落盘。
    private func artworkFromItem(_ item: MPMediaItem) -> Data? {
        guard let artwork = item.artwork,
              let image = artwork.image(at: CGSize(width: 300, height: 300)) else {
            return nil
        }
        return image.jpegData(compressionQuality: 0.85)
    }

    /// 系统 Now Playing 字典里的封面（Apple Music 的封面通常从这里能取到）。
    private func artworkFromNowPlayingInfo(_ info: [String: Any]?) -> Data? {
        guard let info else { return nil }
        if let artwork = info[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork,
           let image = artwork.image(at: CGSize(width: 300, height: 300)) {
            return image.jpegData(compressionQuality: 0.85)
        }
        if let data = info[MPMediaItemPropertyArtwork] as? Data, !data.isEmpty {
            return data
        }
        return nil
    }

    private func keepOnlyArtwork(for trackKey: String) {
        if fetchedArtwork.count > 1 {
            fetchedArtwork = fetchedArtwork.filter { $0.key == trackKey }
        }
    }

    /// 最后兜底：iTunes Search API 按「歌名 + 歌手」取 300px 封面；失败再查网易云搜索 + 歌曲详情。
    /// 仅在系统三个来源全拿不到封面时触发，同一首歌只尝试一次；失败静默保持占位。
    private func requestExternalArtwork(title: String, artist: String, trackKey: String) {
        guard !artworkFetchKeys.contains(trackKey) else { return }
        artworkFetchKeys.insert(trackKey)

        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: artist.isEmpty ? title : "\(title) \(artist)"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let url = components?.url else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]],
                  !results.isEmpty else {
                Task { @MainActor [weak self] in
                    self?.fetchNeteaseArtwork(title: title, artist: artist, trackKey: trackKey)
                }
                return
            }
            let normalizedTitle = TrackSnapshot.normalize(title)
            let picked = results.first(where: {
                TrackSnapshot.normalize(($0["trackName"] as? String) ?? "") == normalizedTitle
            }) ?? results[0]
            guard let artwork100 = picked["artworkUrl100"] as? String else {
                Task { @MainActor [weak self] in
                    self?.fetchNeteaseArtwork(title: title, artist: artist, trackKey: trackKey)
                }
                return
            }
            let artwork300 = artwork100.replacingOccurrences(of: "100x100bb", with: "300x300bb")
            guard let artworkURL = URL(string: artwork300) else { return }

            URLSession.shared.dataTask(with: artworkURL) { [weak self] imageData, _, _ in
                guard let imageData, !imageData.isEmpty else {
                    Task { @MainActor [weak self] in
                        self?.fetchNeteaseArtwork(title: title, artist: artist, trackKey: trackKey)
                    }
                    return
                }
                Task { @MainActor [weak self] in
                    self?.applyExternalArtwork(imageData, trackKey: trackKey)
                }
            }.resume()
        }.resume()
    }

    /// iTunes 找不到（例如部分港台旧歌）时的第二兜底：网易云搜索匹配同歌名/歌手 → 歌曲详情 → 专辑封面 300px。
    private func fetchNeteaseArtwork(title: String, artist: String, trackKey: String) {
        let keyword = "\(title) \(artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty,
              let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://music.163.com/api/search/get/web?s=\(encoded)&type=1&limit=5&offset=0") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let result = json["result"] as? [String: Any],
                  let songs = result["songs"] as? [[String: Any]],
                  !songs.isEmpty else { return }
            let normalizedTitle = TrackSnapshot.normalize(title)
            let normalizedArtist = TrackSnapshot.normalize(artist)
            var fallbackId: Int?
            var pickedId: Int?
            for song in songs {
                guard let sid = (song["id"] as? NSNumber)?.intValue else { continue }
                if fallbackId == nil { fallbackId = sid }
                let name = (song["name"] as? String) ?? ""
                let artists = (song["artists"] as? [[String: Any]])?
                    .compactMap { $0["name"] as? String }
                    .joined(separator: "/") ?? ""
                let nt = TrackSnapshot.normalize(name)
                let na = TrackSnapshot.normalize(artists)
                let titleMatch = nt == normalizedTitle || nt.contains(normalizedTitle) || normalizedTitle.contains(nt)
                let artistMatch = normalizedArtist.isEmpty || na.isEmpty || na.contains(normalizedArtist) || normalizedArtist.contains(na)
                if titleMatch && artistMatch {
                    pickedId = sid
                    break
                }
            }
            guard let songId = pickedId ?? fallbackId,
                  let detailURL = URL(string: "https://music.163.com/api/song/detail?id=\(songId)&ids=%5B\(songId)%5D") else { return }
            var detailRequest = request
            detailRequest.url = detailURL
            Self.fetchData(detailRequest) { detailData in
                guard let detailData,
                      let detailJSON = try? JSONSerialization.jsonObject(with: detailData) as? [String: Any],
                      let detailSongs = detailJSON["songs"] as? [[String: Any]],
                      let first = detailSongs.first,
                      let album = first["album"] as? [String: Any],
                      let pic = album["picUrl"] as? String,
                      !pic.isEmpty else { return }
                let sized = pic.contains("?") ? pic : pic + "?param=300y300"
                guard let picURL = URL(string: sized) else { return }
                Self.fetchData(URLRequest(url: picURL)) { imageData in
                    guard let imageData, !imageData.isEmpty else { return }
                    Task { @MainActor [weak self] in
                        self?.applyExternalArtwork(imageData, trackKey: trackKey)
                    }
                }
            }
        }.resume()
    }

    private func applyExternalArtwork(_ imageData: Data, trackKey: String) {
        fetchedArtwork[trackKey] = imageData
        refresh()
    }

    private nonisolated static func fetchData(_ request: URLRequest, completion: @escaping (Data?) -> Void) {
        URLSession.shared.dataTask(with: request) { data, _, _ in
            completion(data)
        }.resume()
    }

    // MARK: - 工具

    private func number(_ value: Any?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        return nil
    }

    private func dateValue(_ value: Any?) -> Date? {
        if let d = value as? Date { return d }
        if let n = value as? NSNumber { return Date(timeIntervalSince1970: n.doubleValue) }
        return nil
    }
}

// MARK: - MediaRemote 读取（系统正在播放信息）

/// 仅读取系统正在播放信息，用于进度校验与后台兜底。
/// dlopen / dlsym 任意一步失败都会静默跳过，不影响公开 API 路径。
private final class MediaRemoteProbe {

    struct Sample {
        var title: String
        var elapsed: Double
        var rate: Double
        var duration: Double?
        var timestamp: Date?
        var artworkData: Data?
    }

    static let shared = MediaRemoteProbe()

    private typealias GetNowPlayingInfoFn = @convention(c) (DispatchQueue, @escaping @Sendable ([String: Any]) -> Void) -> Void

    private let getInfo: GetNowPlayingInfoFn?

    /// 符号是否可用：设置页诊断用来区分「MediaRemote 不可用」与「系统没返回」。
    var isAvailable: Bool { getInfo != nil }

    private init() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let symbol = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") else {
            getInfo = nil
            return
        }
        getInfo = unsafeBitCast(symbol, to: GetNowPlayingInfoFn.self)
    }

    func fetch(completion: @escaping (Sample?) -> Void) {
        guard let getInfo else {
            completion(nil)
            return
        }
        let queue = DispatchQueue(label: "com.lorence.musicisland.mediaremote")
        getInfo(queue) { dictionary in
            let sample = Self.parse(dictionary)
            DispatchQueue.main.async {
                completion(sample)
            }
        }
    }

    private static func parse(_ dict: [String: Any]) -> Sample? {
        func number(_ keys: [String]) -> Double? {
            for key in keys {
                if let n = dict[key] as? NSNumber { return n.doubleValue }
                if let d = dict[key] as? Double { return d }
            }
            return nil
        }
        func date(_ keys: [String]) -> Date? {
            for key in keys {
                if let d = dict[key] as? Date { return d }
                if let d = dict[key] as? NSNumber { return Date(timeIntervalSince1970: d.doubleValue) }
            }
            return nil
        }
        guard let elapsed = number([
            "kMRMediaRemoteNowPlayingInfoElapsedTime",
            MPNowPlayingInfoPropertyElapsedPlaybackTime
        ]) else {
            return nil
        }
        let rate = number([
            "kMRMediaRemoteNowPlayingInfoPlaybackRate",
            MPNowPlayingInfoPropertyPlaybackRate
        ]) ?? 0
        let title = (dict["kMRMediaRemoteNowPlayingInfoTitle"] as? String)
            ?? (dict[MPMediaItemPropertyTitle] as? String)
            ?? ""
        let duration = number([
            "kMRMediaRemoteNowPlayingInfoDuration",
            MPMediaItemPropertyPlaybackDuration
        ])
        let timestamp = date([
            "kMRMediaRemoteNowPlayingInfoTimestamp",
            "MPNowPlayingInfoPropertyCurrentPlaybackDate"
        ])
        let artworkData = dict["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data
        return Sample(
            title: title,
            elapsed: elapsed,
            rate: rate,
            duration: duration,
            timestamp: timestamp,
            artworkData: artworkData
        )
    }
}