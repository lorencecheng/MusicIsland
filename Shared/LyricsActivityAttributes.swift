//
//  LyricsActivityAttributes.swift
//  MusicIsland · Shared
//
//  Live Activity 的数据契约。
//  设计要点：ContentState 只有 4KB 上限，所以不塞整首歌词，只塞一个「滑动窗口」。
//  窗口内每行带相对时间偏移，Widget 侧用 TimelineView 按 Date 自行推导当前行，
//  这样 App 不必每秒推送更新（每次更新只发生在切歌 / 拖动进度 / 切到窗口末尾时）。
//

import ActivityKit
import Foundation

public struct LyricsActivityAttributes: ActivityAttributes {

    public struct ContentState: Codable, Hashable {

        /// 歌名
        public var title: String
        /// 歌手
        public var artist: String
        /// 封面文件名（已写入 App Group 容器，Widget 直接按文件名读取，见 ArtworkStore）
        public var artworkFileName: String?
        /// 是否正在播放（暂停时 Widget 冻结时钟）
        public var isPlaying: Bool
        /// 当前选用的视觉风格
        public var theme: IslandTheme
        /// 歌曲总时长（秒），用于底部进度条
        public var duration: TimeInterval
        /// 建立本窗口时的播放进度（秒）
        public var anchorElapsed: TimeInterval
        /// 建立本窗口时的系统时间；Widget 用 `anchorElapsed + now - anchorDate` 推算实时进度
        public var anchorDate: Date
        /// 歌词滑动窗口（含当前行及后续若干行），offset 相对 anchorDate
        public var window: [WindowLine]
        /// 窗口首行在整首歌词中的下标
        public var firstLineIndex: Int
        /// 是否已匹配到逐行歌词（false 时展示占位/纯文本）
        public var hasSyncedLyrics: Bool

        public init(
            title: String,
            artist: String,
            artworkFileName: String? = nil,
            isPlaying: Bool,
            theme: IslandTheme,
            duration: TimeInterval,
            anchorElapsed: TimeInterval,
            anchorDate: Date,
            window: [WindowLine],
            firstLineIndex: Int = 0,
            hasSyncedLyrics: Bool = true
        ) {
            self.title = title
            self.artist = artist
            self.artworkFileName = artworkFileName
            self.isPlaying = isPlaying
            self.theme = theme
            self.duration = duration
            self.anchorElapsed = anchorElapsed
            self.anchorDate = anchorDate
            self.window = window
            self.firstLineIndex = firstLineIndex
            self.hasSyncedLyrics = hasSyncedLyrics
        }

        // MARK: 派生量（App / Widget 共用一个算法，避免两边算不一样）

        /// 某一时刻的播放进度（秒）
        public func elapsed(at now: Date) -> TimeInterval {
            let delta = isPlaying ? max(0, now.timeIntervalSince(anchorDate)) : 0
            return min(max(0, anchorElapsed + delta), max(duration, 0.001))
        }

        /// 某一时刻的播放进度 0...1
        public func progress(at now: Date) -> Double {
            guard duration > 0 else { return 0 }
            return min(max(elapsed(at: now) / duration, 0), 1)
        }

        /// 某一时刻应展示的窗口行下标（0 起）。无歌词时返回 nil。
        public func windowIndex(at now: Date) -> Int? {
            guard !window.isEmpty else { return nil }
            let t = elapsed(at: now)
            var answer = 0
            for (i, line) in window.enumerated() {
                if line.offset <= t + 0.001 { answer = i } else { break }
            }
            return answer
        }

        /// 当前行的起始时刻（用于让滚动动画从本行开始时计时）
        public func lineStartDate(index: Int) -> Date {
            guard window.indices.contains(index) else { return anchorDate }
            return anchorDate.addingTimeInterval(window[index].offset - anchorElapsed)
        }
    }

    /// 静态属性：同一首歌复用同一条 Live Activity（切换歌曲时由 App 决定是 update 还是 end+start）
    public var trackKey: String

    public init(trackKey: String) {
        self.trackKey = trackKey
    }
}

/// 窗口内一行：`offset` 是「相对 anchorDate 的秒数」，可为负数（窗口起点早于当前时刻时）。
public struct WindowLine: Codable, Hashable, Identifiable, Sendable {
    public var offset: TimeInterval
    public var text: String

    public var id: TimeInterval { offset }

    public init(offset: TimeInterval, text: String) {
        self.offset = offset
        self.text = text
    }
}

// MARK: - 窗口构建（主 App 使用；Widget 只读）

public enum LyricWindowBuilder {

    /// 单个窗口包含的最大行数（需保证 ContentState < 4KB）
    public static let windowSize = 8
    /// 当当前行推进到窗口第 N 行时，触发一次窗口重建
    public static let refreshThreshold = 4

    /// 以 `elapsed` 时刻为锚点，从整首歌词里截取窗口。
    public static func build(
        lyrics: SyncedLyrics,
        elapsed: TimeInterval,
        now: Date = Date(),
        size: Int = windowSize
    ) -> (window: [WindowLine], firstIndex: Int) {
        guard !lyrics.lines.isEmpty else { return ([], 0) }
        let current = lyrics.index(at: elapsed) ?? 0
        let end = min(lyrics.lines.count, current + size)
        let slice = lyrics.lines[current..<end]
        let window = slice.map { line -> WindowLine in
            // 歌词时间 -> 相对 anchorDate 的偏移（考虑 offset 与当前进度）
            WindowLine(offset: line.time - lyrics.offset - elapsed, text: line.text)
        }
        return (window, current)
    }
}
