//
//  NowPlayingMonitor.swift
//  MusicIsland · 主 App
//
//  读取系统 Apple Music / 音乐 App 的当前播放信息。
//  设计要点：系统播放器的通知并不可靠地覆盖「拖动进度」「暂停后恢复」等全部场景，
//  所以通知只负责快速刷新，0.5s 轮询作为兜底，两条路径汇入同一个 snapshot。
//  本类只做「读取与归一」，不做歌词匹配与活动推送，那些由 LyricsCoordinator 编排。
//

import Foundation
import MediaPlayer
import Observation

@MainActor
@Observable
final class NowPlayingMonitor {

    /// 当前播放快照；没有正在播放的曲目时为 nil，UI 据此展示引导文案。
    var snapshot: TrackSnapshot?

    /// 媒体库权限被拒绝或受限时置 true，UI 提示用户前往系统设置开启。
    var authorizationDenied: Bool = false

    private let player = MPMusicPlayerController.systemMusicPlayer
    private var pollTask: Task<Void, Never>?
    /// 通知观察者 token。
    /// deinit 属于非隔离上下文，Swift 不允许在 deinit 里引用 @MainActor 隔离的 var，
    /// 因此用 nonisolated(unsafe) 开放释放路径的只读注销（回调统一回主线程，无并发读写）。
    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []

    init() {
        // 不调用 beginGeneratingPlaybackNotifications，下面两条状态变更通知根本不会投递。
        player.beginGeneratingPlaybackNotifications()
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
        guard let item = player.nowPlayingItem else {
            snapshot = nil
            return
        }

        snapshot = TrackSnapshot(
            title: item.title ?? "",
            artist: item.artist ?? "",
            album: item.albumTitle ?? "",
            duration: item.playbackDuration,
            elapsed: player.currentPlaybackTime,
            isPlaying: player.playbackState == .playing,
            artworkData: artworkData(from: item),
            capturedAt: Date()
        )
    }

    /// 封面只取 300pt 以内的缩略图，避免把全尺寸封面读进内存；JPEG 压缩交给下游落盘。
    private func artworkData(from item: MPMediaItem) -> Data? {
        guard let artwork = item.artwork,
              let image = artwork.image(at: CGSize(width: 300, height: 300)) else {
            return nil
        }
        return image.jpegData(compressionQuality: 0.85)
    }
}
