//
//  NowPlayingMonitor.swift
//  MusicIsland · 主 App
//
//  读取系统 Apple Music / 音乐 App 的当前播放信息。
//
//  v1.5 P0 修复：`MPMusicPlayerController.systemMusicPlayer.currentPlaybackTime`
//  在 iOS 26/27 上可能恒返回 0（真机实测：Apple Music 0:35，卡片始终从 0:00 起算，
//  锁屏 / 灵动岛 / 主界面三处同时慢 35 秒）。现在改为「多源进度解析」：
//    1) currentPlaybackTime（公开 API，> 0.5s 且未冻结时最可信）；
//    2) MPNowPlayingInfoCenter.nowPlayingInfo 的 ElapsedPlaybackTime + PlaybackRate
//       （有 CurrentPlaybackDate 用它做基准；没有则用首次观测时间做基线外推）；
//    3) 系统私有 MediaRemote 的 NowPlayingInfo（弱链接 dlopen，失败静默跳过）；
//    4) 连续性锚点（同一首歌上一次可信读数 + 墙钟外推，持久化到 UserDefaults，
//       App 重启 / 后台挂起恢复后也不会把进度重置为 0）。
//  四路读数统一折算到「此刻」的秒数，再写入 TrackSnapshot.elapsed + capturedAt，
//  下游 LyricsCoordinator / 锁屏卡片 / 灵动岛 / 主界面 / 车载模式共用同一份快照。
//
//  封面同理做多源兜底：nowPlayingItem.artwork → nowPlayingInfo 的 Artwork →
//  MediaRemote ArtworkData → iTunes Search API（按歌名歌手查 300px 封面）。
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
    /// 上一次读到的 currentPlaybackTime 原始值；连续两次相同且明显落后于连续性锚点时判定为「冻结」。
    private var previousRawPlayerTime: TimeInterval?
    /// nowPlayingInfo 基线：同一首歌、同一原始 elapsed 时用首次观测时间外推。
    private var infoBaseline: (trackKey: String, value: Double, rate: Double, observedAt: Date)?

    // MARK: MediaRemote 兜底

    private struct RemoteSample {
        var title: String
        var elapsed: Double
        var rate: Double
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
        let isPlaying: Bool
        if musicState == .playing || musicState == .seekingForward || musicState == .seekingBackward {
            isPlaying = true
        } else if musicState == .stopped && infoPlaybackState == .playing {
            isPlaying = true
        } else {
            isPlaying = false
        }

        let trackKey = TrackSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: duration
        ).cacheKey

        // ── 各路原始读数 ──────────────────────────────────────────────
        let rawPlayerTime = player.currentPlaybackTime
        let playerTime: Double? = (rawPlayerTime.isFinite && rawPlayerTime > 0) ? rawPlayerTime : nil

        let infoElapsed = number(info?[MPNowPlayingInfoPropertyElapsedPlaybackTime])
        let infoProgress = number(info?[MPNowPlayingInfoPropertyPlaybackProgress])
        let infoRate = number(info?[MPNowPlayingInfoPropertyPlaybackRate])
            ?? number(info?[MPNowPlayingInfoPropertyDefaultPlaybackRate])
        let infoRefDate = dateValue(info?["MPNowPlayingInfoPropertyCurrentPlaybackDate"])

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

        let remoteDerived = resolveRemoteDerived(title: title, now: now, duration: duration)

        let continuity: Double? = {
            guard let anchor = lastAnchor, anchor.trackKey == trackKey else { return nil }
            let delta = anchor.isPlaying ? max(0, now.timeIntervalSince(anchor.capturedAt)) : 0
            return anchor.elapsed + delta
        }()

        // ── 选择读数 ────────────────────────────────────────────────
        // 「冻结」判定：currentPlaybackTime 连续两次读数完全相同，但连续性锚点已经领先 > 2.5s。
        let rawIsPlayingFrozen: Bool = {
            guard let playerTime, isPlaying, let previousRawPlayerTime else { return false }
            guard abs(previousRawPlayerTime - playerTime) < 0.01 else { return false }
            guard let continuity else { return false }
            return continuity - playerTime > 2.5
        }()

        var elapsed: Double
        var source: String

        // 优先级：player（未被 0/冻结）→ MediaRemote → nowPlayingInfo → 连续性锚点。
        // MediaRemote 排在 nowPlayingInfo 前面：后者的字典在别的 App 场景下可能是陈旧的静态基准
        // （elapsed=0 + rate=1），外推后会从 0 慢慢爬；MediaRemote 带系统时间戳，更接近真实进度。
        if let playerTime, playerTime > 0.5, !rawIsPlayingFrozen, isPlausible(playerTime, duration: duration) {
            elapsed = playerTime
            source = "player.currentPlaybackTime"
        } else if let remoteDerived, remoteDerived > 0.5, isPlausible(remoteDerived, duration: duration) {
            elapsed = remoteDerived
            source = "MediaRemote"
        } else if let infoDerived, infoDerived > 0.5, isPlausible(infoDerived, duration: duration) {
            elapsed = infoDerived
            source = "nowPlayingInfo"
        } else if let continuity, continuity > 0.5, isPlausible(continuity, duration: duration) {
            elapsed = continuity
            source = "连续性锚点"
        } else if let playerTime, isPlausible(playerTime, duration: duration) {
            elapsed = playerTime
            source = "player.currentPlaybackTime(起点)"
        } else if let infoDerived, isPlausible(infoDerived, duration: duration) {
            elapsed = infoDerived
            source = "nowPlayingInfo(起点)"
        } else if let remoteDerived, isPlausible(remoteDerived, duration: duration) {
            elapsed = remoteDerived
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

        // 公开源不可用时，每秒异步问一次 MediaRemote（拿到后立刻再刷新一次并采用）。
        let publicUsable = (playerTime.map { $0 > 0.5 } ?? false) || (infoDerived.map { $0 > 0.5 } ?? false)
        if !publicUsable, !remoteFetchInFlight, now.timeIntervalSince(lastRemoteFetchAt) >= 1.0 {
            requestRemoteSample(now: now)
        }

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
            infoElapsed: infoElapsed,
            infoRate: infoRate,
            infoDerived: infoDerived,
            remoteDerived: remoteDerived,
            continuity: continuity,
            infoTitleSeen: info?[MPMediaItemPropertyTitle] != nil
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

    private func resolveRemoteDerived(title: String, now: Date, duration: TimeInterval) -> Double? {
        guard let sample = remoteSample, matchesTitle(sample.title, title) else { return nil }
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
        if remoteTitle.isEmpty || localTitle.isEmpty { return true }
        return remoteTitle == localTitle
    }

    private func makeDiagnostic(
        source: String,
        elapsed: Double,
        rawPlayerTime: Double,
        infoElapsed: Double?,
        infoRate: Double?,
        infoDerived: Double?,
        remoteDerived: Double?,
        continuity: Double?,
        infoTitleSeen: Bool
    ) -> String {
        func f(_ v: Double?) -> String {
            guard let v, v.isFinite else { return "—" }
            return String(format: "%.1f", v)
        }
        let infoPart = infoTitleSeen ? "info=\(f(infoElapsed))" : "info=空"
        return [
            "采用 \(source) → \(f(elapsed))s",
            "player=\(f(rawPlayerTime)) · \(infoPart) · rate=\(f(infoRate))",
            "info 推算=\(f(infoDerived)) · MediaRemote=\(f(remoteDerived)) · 锚点续推=\(f(continuity))"
        ].joined(separator: "\n")
    }

    private func requestRemoteSample(now: Date) {
        remoteFetchInFlight = true
        lastRemoteFetchAt = now
        MediaRemoteProbe.shared.fetch { [weak self] sample in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.remoteFetchInFlight = false
                if let sample {
                    self.remoteSample = RemoteSample(
                        title: sample.title,
                        elapsed: sample.elapsed,
                        rate: sample.rate,
                        timestamp: sample.timestamp,
                        receivedAt: Date(),
                        artworkData: sample.artworkData
                    )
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

    /// 最后兜底：iTunes Search API 按「歌名 + 歌手」取 300px 封面。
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
                  !results.isEmpty else { return }
            let normalizedTitle = TrackSnapshot.normalize(title)
            let picked = results.first(where: {
                TrackSnapshot.normalize(($0["trackName"] as? String) ?? "") == normalizedTitle
            }) ?? results[0]
            guard let artwork100 = picked["artworkUrl100"] as? String else { return }
            let artwork300 = artwork100.replacingOccurrences(of: "100x100bb", with: "300x300bb")
            guard let artworkURL = URL(string: artwork300) else { return }

            URLSession.shared.dataTask(with: artworkURL) { [weak self] imageData, _, _ in
                guard let imageData, !imageData.isEmpty else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.fetchedArtwork[trackKey] = imageData
                    self.refresh()
                }
            }.resume()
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

// MARK: - MediaRemote 弱链接兜底

/// 仅读取系统正在播放信息，用于在公开 API 拿不到进度时兜底。
/// dlopen / dlsym 任意一步失败都会静默跳过，不影响公开 API 路径。
private final class MediaRemoteProbe {

    struct Sample {
        var title: String
        var elapsed: Double
        var rate: Double
        var timestamp: Date?
        var artworkData: Data?
    }

    static let shared = MediaRemoteProbe()

    private typealias GetNowPlayingInfoFn = @convention(c) (DispatchQueue, @escaping @Sendable ([String: Any]) -> Void) -> Void

    private let getInfo: GetNowPlayingInfoFn?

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
        let timestamp = date([
            "kMRMediaRemoteNowPlayingInfoTimestamp",
            "MPNowPlayingInfoPropertyCurrentPlaybackDate"
        ])
        let artworkData = dict["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data
        return Sample(title: title, elapsed: elapsed, rate: rate, timestamp: timestamp, artworkData: artworkData)
    }
}