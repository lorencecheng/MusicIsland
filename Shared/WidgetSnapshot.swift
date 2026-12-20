//
//  WidgetSnapshot.swift
//  MusicIsland · Shared
//
//  v1.7：负一屏 / 桌面「今天视图」小组件的数据快照。
//  小组件不能像 Live Activity 一样由 App 高频更新；主 App 在每次推送/心跳时把
//  当前歌曲、封面文件名与后续若干句歌词的绝对切换时刻写入 App Group，
//  小组件用 TimelineProvider 预排未来 entry，并在需要时由 App 调用 reloadTimelines。
//

import Foundation
import WidgetKit

public struct WidgetLyricLine: Codable, Equatable, Identifiable {
    public var id: Int
    public var text: String
    /// 该句开始显示的绝对墙钟时刻（已按锚点换算好）。
    public var startDate: Date

    public init(id: Int, text: String, startDate: Date) {
        self.id = id
        self.text = text
        self.startDate = startDate
    }
}

public struct TodayWidgetSnapshot: Codable, Equatable {
    public var title: String
    public var artist: String
    public var artworkFileName: String?
    public var duration: TimeInterval
    public var anchorElapsed: TimeInterval
    public var anchorDate: Date
    public var isPlaying: Bool
    public var hasLyrics: Bool
    /// 从当前句开始（含）的后续歌词行，按 startDate 升序。
    public var lines: [WidgetLyricLine]
    public var updatedAt: Date

    public init(
        title: String,
        artist: String,
        artworkFileName: String? = nil,
        duration: TimeInterval,
        anchorElapsed: TimeInterval,
        anchorDate: Date,
        isPlaying: Bool,
        hasLyrics: Bool,
        lines: [WidgetLyricLine],
        updatedAt: Date = Date()
    ) {
        self.title = title
        self.artist = artist
        self.artworkFileName = artworkFileName
        self.duration = duration
        self.anchorElapsed = anchorElapsed
        self.anchorDate = anchorDate
        self.isPlaying = isPlaying
        self.hasLyrics = hasLyrics
        self.lines = lines
        self.updatedAt = updatedAt
    }

    public func elapsed(at now: Date) -> TimeInterval {
        let delta = isPlaying ? max(0, now.timeIntervalSince(anchorDate)) : 0
        return min(max(0, anchorElapsed + delta), max(duration, 0.001))
    }

    public func progress(at now: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(elapsed(at: now) / duration, 0), 1)
    }

    /// 歌曲 0:00 对应的墙钟时刻。
    public var timelineStart: Date {
        anchorDate.addingTimeInterval(-min(max(0, anchorElapsed), max(0, duration)))
    }

    /// 歌曲结束对应的墙钟时刻。
    public var timelineEnd: Date {
        let safe = timelineStart
        return max(anchorDate.addingTimeInterval(max(0.1, duration - min(max(0, anchorElapsed), max(0, duration)))),
                   safe.addingTimeInterval(0.1))
    }

    public func lineIndex(at now: Date) -> Int? {
        guard hasLyrics, !lines.isEmpty else { return nil }
        var answer = 0
        for (i, line) in lines.enumerated() {
            if line.startDate <= now { answer = i } else { break }
        }
        return answer
    }

    public func currentText(at now: Date) -> String {
        guard hasLyrics, let i = lineIndex(at: now), lines.indices.contains(i) else {
            return "暂无歌词"
        }
        return lines[i].text
    }

    public func nextText(at now: Date) -> String? {
        guard hasLyrics, let i = lineIndex(at: now), lines.indices.contains(i + 1) else {
            return nil
        }
        return lines[i + 1].text
    }

    public static let placeholder = TodayWidgetSnapshot(
        title: "MusicIsland",
        artist: "正在播放",
        artworkFileName: nil,
        duration: 0,
        anchorElapsed: 0,
        anchorDate: Date(),
        isPlaying: false,
        hasLyrics: false,
        lines: [],
        updatedAt: Date()
    )
}

public enum TodayWidgetStore {

    /// Widget kind（WidgetCenter reloadTimelines 的标识）。
    public static let kind = "MusicIslandTodayWidget"
    private static let storageKey = "island.widget.today.snapshot.v1"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: MusicIslandConfig.appGroupID)
    }

    public static func load() -> TodayWidgetSnapshot? {
        guard let data = defaults?.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(TodayWidgetSnapshot.self, from: data)
    }

    public static func save(_ snapshot: TodayWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults?.set(data, forKey: storageKey)
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }

    public static func clear() {
        defaults?.removeObject(forKey: storageKey)
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
}
