//
//  LiveActivityIntents.swift
//  MusicIsland · Shared（同时编入主 App 与 Live Activity 扩展）
//
//  灵动岛展开态三键（上一首 / 暂停·播放 / 下一首）与锁屏刷新键的交互入口。
//  iOS 17+：Live Activity 内 `Button(intent:)` + `LiveActivityIntent` 由系统在 App 进程内执行，
//  不把 App 拉到前台。播放控制使用 MPMusicPlayerController.systemMusicPlayer（与 NowPlayingMonitor 同源）。
//  若某个系统版本不允许在扩展场景执行，系统会忽略该 intent，不会崩溃；歌词与进度展示不受影响。
//

import AppIntents
import Foundation
import MediaPlayer

extension Notification.Name {
    /// 锁屏刷新键被按下（App 进程内）；LyricsCoordinator 监听后重载歌词并重新锚定。
    public static let musicIslandRefreshRequested = Notification.Name("musicisland.refresh.requested")
}

// MARK: - 上一首

struct MusicIslandPreviousIntent: LiveActivityIntent {

    static var title: LocalizedStringResource = "上一首"

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MPMusicPlayerController.systemMusicPlayer.skipToPreviousItem()
        }
        return .result()
    }
}

// MARK: - 暂停 / 播放

struct MusicIslandPlayPauseIntent: LiveActivityIntent {

    static var title: LocalizedStringResource = "播放或暂停"

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let player = MPMusicPlayerController.systemMusicPlayer
            if player.playbackState == .playing {
                player.pause()
            } else {
                player.play()
            }
        }
        return .result()
    }
}

// MARK: - 下一首

struct MusicIslandNextIntent: LiveActivityIntent {

    static var title: LocalizedStringResource = "下一首"

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MPMusicPlayerController.systemMusicPlayer.skipToNextItem()
        }
        return .result()
    }
}

// MARK: - 锁屏刷新（重载歌词并重新锚定）

struct MusicIslandRefreshIntent: LiveActivityIntent {

    static var title: LocalizedStringResource = "重载歌词"

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            // Intent 由系统在 App 进程内执行：进程内通知是主路径；标记位同时写标准域与 App Group，
            // 兼容「App 刚被拉起、观察者尚未注册」与「自签环境 App Group 不可用」两种情况。
            UserDefaults.standard.set(true, forKey: MusicIslandConfig.refreshRequestKey)
            UserDefaults(suiteName: MusicIslandConfig.appGroupID)?
                .set(true, forKey: MusicIslandConfig.refreshRequestKey)
            NotificationCenter.default.post(name: .musicIslandRefreshRequested, object: nil)
        }
        return .result()
    }
}