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
        /// 封面缩略图（JPEG，原始字节 ≤ 1.4KB）。v1.4 新增：锁屏卡片由系统独立快照进程渲染，
        /// 读 App Group 文件会静默失败、退化成占位音符；把极小缩略图直接随 ContentState 下发后，
        /// 锁屏与灵动岛都从同一份内存数据解码，不再依赖容器文件权限。整体 JSON 由 App 侧守卫在 4KB 内。
        public var artworkData: Data?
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
        /// 当前句的译文（可选；App 内开启「歌词翻译」并译好后随状态下发，锁屏卡在原文下多显示一行）
        public var translation: String?

        public init(
            title: String,
            artist: String,
            artworkFileName: String? = nil,
            artworkData: Data? = nil,
            isPlaying: Bool,
            theme: IslandTheme,
            duration: TimeInterval,
            anchorElapsed: TimeInterval,
            anchorDate: Date,
            window: [WindowLine],
            firstLineIndex: Int = 0,
            hasSyncedLyrics: Bool = true,
            translation: String? = nil
        ) {
            self.title = title
            self.artist = artist
            self.artworkFileName = artworkFileName
            self.artworkData = artworkData
            self.isPlaying = isPlaying
            self.theme = theme
            self.duration = duration
            self.anchorElapsed = anchorElapsed
            self.anchorDate = anchorDate
            self.window = window
            self.firstLineIndex = firstLineIndex
            self.hasSyncedLyrics = hasSyncedLyrics
            self.translation = translation
        }

        // MARK: 派生量（App / Widget 共用一个算法，避免两边算不一样）

        /// 某一时刻的播放进度（秒）
        public func elapsed(at now: Date) -> TimeInterval {
            let delta = isPlaying ? max(0, now.timeIntervalSince(anchorDate)) : 0
            let safeAnchor = anchorElapsed.isFinite ? anchorElapsed : 0
            let safeDuration = (duration.isFinite && duration > 0) ? duration : 0
            let raw = safeAnchor + delta
            guard raw.isFinite else { return 0 }
            return min(max(0, raw), max(safeDuration, 0.001))
        }

        /// 某一时刻的播放进度 0...1
        public func progress(at now: Date) -> Double {
            guard duration.isFinite, duration > 0 else { return 0 }
            let value = elapsed(at: now) / duration
            guard value.isFinite else { return 0 }
            return min(max(value, 0), 1)
        }

        /// 某一时刻应展示的窗口行下标（0 起）。无歌词时返回 nil。
        ///
        /// v1.4 修复：`window[i].offset` 是「相对 anchorDate 的秒数」（可为负），不是整首歌的绝对进度。
        /// 旧实现拿它和 `elapsed(at:)`（如 1:50 = 110s）比较，110 永远大于窗口内所有 offset，
        /// 于是恒定返回窗口最后一行——锁屏/展开态的「当前句」因此落到 8 行窗口的末行（常为空行或间奏行）；
        /// 同时 Coordinator 的 `windowIndex >= refreshThreshold` 恒为真，每 0.5s 疯狂推送触发系统节流。
        /// 现在改为与「距锚点经过的秒数」比较；暂停时进度冻结，按 0 处理。
        public func windowIndex(at now: Date) -> Int? {
            guard !window.isEmpty else { return nil }
            let sinceAnchor: TimeInterval = isPlaying ? max(0, now.timeIntervalSince(anchorDate)) : 0
            var answer = 0
            for (i, line) in window.enumerated() {
                if line.offset <= sinceAnchor + 0.001 { answer = i } else { break }   // 1ms 容差仅吸收浮点误差，不做提前切换
            }
            return answer
        }

        /// 当前行的起始时刻（用于让滚动动画从本行开始时计时）。
        /// offset 已是相对 anchorDate 的秒数，直接相加；旧实现多减了一次 anchorElapsed，滚动相位整体错位。
        public func lineStartDate(index: Int) -> Date {
            guard window.indices.contains(index) else { return anchorDate }
            return anchorDate.addingTimeInterval(window[index].offset)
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

    /// 单个窗口包含的最大行数。v1.4：8 → 48。窗口按「当前行前一行 → 歌曲结束」截取，
    /// 常见歌曲整首剩余歌词（约 20–40 行）能一次装下，Widget 仅凭 ContentState 即可本地推导到歌尾，
    /// 即使 App 被系统挂起、Audio 保活被掐断，锁屏 / 灵动岛的歌词仍与歌曲同步走完整首。
    /// 整包体积由 App 侧 4KB 守卫控制（超限先丢内嵌封面、再从窗口尾部收缩）。
    public static let windowSize = 48
    /// 窗口将尽阈值：当前行推进到窗口末段（且至少越过该下标）才触发一次重建。
    /// 窗口通常已覆盖到歌尾，整首歌几乎不再需要中途推送；只有超长歌词（>48 行）才会续窗。
    public static let refreshThreshold = 4

    /// 以 `elapsed` 时刻为锚点，从整首歌词里截取窗口。
    /// 起点取 `current - 1`（不是 current），让间奏空行期间 Widget 有「上一句」可回退展示。
    public static func build(
        lyrics: SyncedLyrics,
        elapsed: TimeInterval,
        now: Date = Date(),
        size: Int = windowSize
    ) -> (window: [WindowLine], firstIndex: Int) {
        guard !lyrics.lines.isEmpty else { return ([], 0) }
        let current = lyrics.index(at: elapsed) ?? 0
        let start = max(0, current - 1)
        let end = min(lyrics.lines.count, start + size)
        let slice = lyrics.lines[start..<end]
        let window = slice.map { line -> WindowLine in
            // 歌词时间 -> 相对 anchorDate 的偏移（考虑 offset 与当前进度）
            WindowLine(offset: line.time - lyrics.offset - elapsed, text: line.text)
        }
        return (window, start)
    }
}
