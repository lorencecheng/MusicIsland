//
//  LyricModels.swift
//  MusicIsland · Shared
//
//  共享数据契约：歌词行 / 整首歌歌词 / 当前播放快照。
//  该文件同时编译进主 App 与 Live Activity Widget 两个 target，任何改动必须两边同时成立。
//  只允许依赖 Foundation，不得引入 UIKit / SwiftUI / ActivityKit。
//

import Foundation

// MARK: - 单行歌词

/// 一行歌词。`time` 为相对歌曲起点的绝对秒数。
public struct LyricLine: Codable, Hashable, Sendable, Identifiable {
    /// 该行开始的播放时间（秒）
    public var time: TimeInterval
    /// 该行文本（已去除 LRC 时间标签，可能为空行——用于间奏留白）
    public var text: String

    public var id: TimeInterval { time }

    public init(time: TimeInterval, text: String) {
        self.time = time
        self.text = text
    }
}

// MARK: - 整首歌的歌词

/// 一首歌解析后的歌词数据。
public struct SyncedLyrics: Codable, Hashable, Sendable {

    /// 歌词来源，便于 UI 上标注。
    public enum Source: String, Codable, Hashable, Sendable {
        case lrclib      // 来自 LRCLIB 第三方曲库
        case netease     // 来自网易云音乐公开歌词接口（LRCLIB 未收录时的兜底）
        case qq          // 来自 QQ 音乐公开歌词接口（兜底）
        case kugou       // 来自酷狗公开歌词接口（兜底）
        case manual      // 用户手动粘贴
        case placeholder // 未匹配到，展示占位文案
    }

    /// 按时间正序排列的歌词行
    public var lines: [LyricLine]
    /// 全局偏移（秒）。LRC 的 `[offset:+/-ms]` 与 LRCLIB 的 offset 统一折算到此字段，取正值表示歌词提前。
    public var offset: TimeInterval
    /// 是否为逐行时间轴歌词（false 表示只有纯文本，无法跟随）
    public var isSynced: Bool
    /// 纯文本兜底
    public var plainText: String?
    public var source: Source
    public var title: String?
    public var artist: String?
    /// 逐句译文（原文行 → 译文行），来自网易云 tlyric 等带译文的歌词源；可选。
    public var translations: [String: String]?

    public init(
        lines: [LyricLine] = [],
        offset: TimeInterval = 0,
        isSynced: Bool = true,
        plainText: String? = nil,
        source: Source = .lrclib,
        title: String? = nil,
        artist: String? = nil,
        translations: [String: String]? = nil
    ) {
        self.lines = lines
        self.offset = offset
        self.isSynced = isSynced
        self.plainText = plainText
        self.source = source
        self.title = title
        self.artist = artist
        self.translations = translations
    }

    public var isEmpty: Bool { lines.isEmpty && (plainText?.isEmpty ?? true) }

    public static let placeholder = SyncedLyrics(
        lines: [],
        isSynced: false,
        plainText: "暂无歌词 · 正在为你匹配",
        source: .placeholder
    )

    /// 返回 `time`（秒，已含 offset 折算）时刻应高亮的行下标。
    /// - 早于第一行：返回 nil
    /// - 二分查找，O(log n)
    public func index(at time: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }
        let t = time - offset
        if t < lines[0].time { return nil }
        var low = 0
        var high = lines.count - 1
        var answer = 0
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= t {
                answer = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return answer
    }

    /// 返回某行已持续的时间（秒），用于判断该行是否该开始滚动。
    public func elapsedInLine(at time: TimeInterval, index: Int) -> TimeInterval {
        guard lines.indices.contains(index) else { return 0 }
        return max(0, time - offset - lines[index].time)
    }
}

// MARK: - 播放快照

/// 从系统音乐播放器读到的当前播放信息快照。
public struct TrackSnapshot: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    /// 已播放秒数
    public var elapsed: TimeInterval
    public var isPlaying: Bool
    /// 封面原图（可能为空）
    public var artworkData: Data?
    /// 读取到这份快照的瞬间（wall clock）。推送时用它把 elapsed 外推到锚点时刻，
    /// 消除「轮询间隔 / 网络耗时」带来的固定滞后（v1.4）。
    public var capturedAt: Date

    public init(
        title: String = "",
        artist: String = "",
        album: String = "",
        duration: TimeInterval = 0,
        elapsed: TimeInterval = 0,
        isPlaying: Bool = false,
        artworkData: Data? = nil,
        capturedAt: Date = Date()
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.elapsed = elapsed
        self.isPlaying = isPlaying
        self.artworkData = artworkData
        self.capturedAt = capturedAt
    }

    /// 把快照里的 elapsed 外推到 `date` 时刻（仅播放中前进；暂停冻结）。用于推送给 Live Activity
    /// 之前对齐锚点，保证 anchorElapsed 与 anchorDate 描述的是同一瞬间的播放位置。
    public func playbackElapsed(at date: Date) -> TimeInterval {
        let delta = isPlaying ? max(0, date.timeIntervalSince(capturedAt)) : 0
        let raw = elapsed + delta
        let upper = duration > 0 ? duration : raw
        return min(max(0, raw), max(0, upper))
    }

    public var isEmpty: Bool { title.trimmingCharacters(in: .whitespaces).isEmpty }

    /// 用于 LRCLIB 匹配与本地缓存的稳定 key（时长取整到秒，避免浮点抖动）。
    public var cacheKey: String {
        let t = Self.normalize(title)
        let a = Self.normalize(artist)
        return "\(t)|\(a)|\(Int(duration.rounded()))"
    }

    /// 归一化：去括号附加信息、大小写、多余空格。用于跨来源匹配。
    public static func normalize(_ raw: String) -> String {
        var s = raw.lowercased()
        // 去掉 (feat. xxx) [Remastered] - Live 之类尾巴
        for pattern in [#"\s*[\(\[].*?[\)\]]"#, #"\s*-\s*(remaster(ed)?|live|acoustic|demo|version).*$"#] {
            s = s.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: "&", with: "and")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " "))
        s = String(s.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })
        return s.split(separator: " ").joined(separator: " ")
    }
}

// MARK: - 小工具

public enum LyricsTimeFormat {
    /// 123.4 -> "2:03"
    public static func clock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
