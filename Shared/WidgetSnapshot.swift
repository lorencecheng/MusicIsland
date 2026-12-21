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
    /// v1.7.2：App Group 容器内的 JSON 文件镜像（cfprefsd 尚未落盘 / 跨进程偏好域不一致时的第二条通道）。
    private static let snapshotFileName = "today-widget-snapshot.json"

    /// 候选 App Group（签名 entitlements → Info 注入 → 默认值，见 MusicIslandConfig.appGroupCandidates）。
    private static var candidateGroupIDs: [String] { MusicIslandConfig.appGroupCandidates }

    private static func containerDirectory(for groupID: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    private static func fileURL(for groupID: String) -> URL? {
        containerDirectory(for: groupID)?.appendingPathComponent(snapshotFileName)
    }

    private static func decode(_ data: Data?) -> TodayWidgetSnapshot? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(TodayWidgetSnapshot.self, from: data)
    }

    /// v1.7.2：逐个候选 group 扫描「UserDefaults + 容器文件」两条通道，取 updatedAt 最新的一份。
    /// 这样即使自签工具把 group 名改写后 App 与扩展解析出的候选顺序不同，也能读到同一份快照。
    public static func load() -> TodayWidgetSnapshot? {
        var best: TodayWidgetSnapshot?
        for groupID in candidateGroupIDs {
            let defaultsSnap: TodayWidgetSnapshot? = decode(
                UserDefaults(suiteName: groupID)?.data(forKey: storageKey)
            )
            let fileSnap: TodayWidgetSnapshot? = fileURL(for: groupID)
                .flatMap { try? Data(contentsOf: $0) }
                .flatMap { decode($0) }
            for candidate in [defaultsSnap, fileSnap] {
                guard let candidate else { continue }
                if best == nil || candidate.updatedAt > best!.updatedAt {
                    best = candidate
                }
            }
        }
        return best
    }

    /// 主 App 调用：写入所有候选 group 的 UserDefaults + 容器文件，并立刻刷新小组件时间线。
    /// 返回实际写入成功的 group 列表（设置页诊断展示）；空串表示所有候选都不可用。
    @discardableResult
    public static func save(_ snapshot: TodayWidgetSnapshot) -> String {
        guard let data = try? JSONEncoder().encode(snapshot) else { return "" }
        var written: [String] = []
        for groupID in candidateGroupIDs {
            // 只写真实可用的 App Group 容器：未授权的 group 调 UserDefaults(suiteName:) 会落到
            // App 自己的偏好域（扩展读不到），算成功反而误导诊断，因此以 containerURL 为准。
            let container = containerDirectory(for: groupID)
            var ok = false
            if container != nil, let defaults = UserDefaults(suiteName: groupID) {
                defaults.set(data, forKey: storageKey)
                // 立刻刷到 cfprefsd：否则 reloadTimelines 触发的扩展读取可能撞上尚未落盘的旧值。
                defaults.synchronize()
                ok = true
            }
            if let container {
                let url = container.appendingPathComponent(snapshotFileName)
                if (try? data.write(to: url, options: .atomic)) != nil { ok = true }
            }
            if ok { written.append(groupID) }
        }
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        return written.joined(separator: ",")
    }

    public static func clear() {
        for groupID in candidateGroupIDs {
            UserDefaults(suiteName: groupID)?.removeObject(forKey: storageKey)
            if let url = fileURL(for: groupID) { try? FileManager.default.removeItem(at: url) }
        }
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }

    /// 设置页诊断用：当前进程解析到的候选 group 与各自容器可用性。
    public static func bridgeDiagnostic() -> String {
        candidateGroupIDs.map { id -> String in
            let container = containerDirectory(for: id) != nil ? "容器✓" : "容器✗"
            return "\(id)（\(container)）"
        }.joined(separator: " · ")
    }
}
