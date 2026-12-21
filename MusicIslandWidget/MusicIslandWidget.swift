//
//  MusicIslandWidget.swift
//  MusicIslandTodayWidget · 负一屏「今天视图」/ 桌面小组件
//
//  数据来自 App Group 的 TodayWidgetSnapshot（JSON）：主 App 在推送/心跳时写入并
//  reloadTimelines；TimelineProvider 预排后续歌词句的绝对切换时刻，时间与进度条用
//  系统自走的 Text(timerInterval:) / ProgressView(timerInterval:)，无需每秒刷新。
//

import SwiftUI
import UIKit
import WidgetKit

private enum TodayWidgetPalette {
    static let accent = Color(red: 0.000, green: 0.443, blue: 0.925)
    static let ink = Color(red: 0.043, green: 0.051, blue: 0.071)
    static let secondary = Color(red: 0.373, green: 0.420, blue: 0.478)
    static let surfaceTop = Color(red: 0.992, green: 0.996, blue: 1.000)
    static let surfaceBottom = Color(red: 0.918, green: 0.938, blue: 0.972)
    static let deepLink = URL(string: "musicisland://today?source=widget")!
}

struct TodayWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: TodayWidgetSnapshot?
}

struct TodayWidgetProvider: TimelineProvider {

    func placeholder(in context: Context) -> TodayWidgetEntry {
        TodayWidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayWidgetEntry) -> Void) {
        completion(TodayWidgetEntry(date: Date(), snapshot: TodayWidgetStore.load() ?? .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayWidgetEntry>) -> Void) {
        let now = Date()
        guard let snapshot = TodayWidgetStore.load() else {
            let entry = TodayWidgetEntry(date: now, snapshot: nil)
            completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(30 * 60))))
            return
        }
        var entries: [TodayWidgetEntry] = [TodayWidgetEntry(date: now, snapshot: snapshot)]
        // 预排未来 2 小时内每句歌词的开始时刻：系统到点自动切到对应 entry，不依赖 App 当场推送。
        let horizon = now.addingTimeInterval(2 * 60 * 60)
        var seenDates = Set<Int>()
        seenDates.insert(Int(now.timeIntervalSince1970))
        for line in snapshot.lines where line.startDate > now && line.startDate <= horizon {
            let stamp = Int(line.startDate.timeIntervalSince1970)
            guard !seenDates.contains(stamp) else { continue }
            seenDates.insert(stamp)
            entries.append(TodayWidgetEntry(date: line.startDate, snapshot: snapshot))
        }
        // 15 分钟后请求系统重新加载（实际刷新节奏由系统预算决定）。
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60))))
    }
}

struct MusicIslandTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TodayWidgetStore.kind, provider: TodayWidgetProvider()) { entry in
            TodayWidgetView(entry: entry)
                .widgetURL(TodayWidgetPalette.deepLink)
                .containerBackground(for: .widget) {
                    LinearGradient(
                        colors: [TodayWidgetPalette.surfaceTop, TodayWidgetPalette.surfaceBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
        }
        .configurationDisplayName("MusicIsland 歌词")
        .description("负一屏 / 桌面查看当前播放、当前句歌词与进度。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

// MARK: - Views

private struct TodayWidgetView: View {
    let entry: TodayWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot {
            switch family {
            case .accessoryRectangular:
                AccessoryRectangularTodayView(snapshot: snapshot, date: entry.date)
            case .systemMedium:
                MediumTodayWidgetView(snapshot: snapshot, date: entry.date)
            default:
                SmallTodayWidgetView(snapshot: snapshot, date: entry.date)
            }
        } else {
            EmptyTodayWidgetView()
        }
    }
}

private struct WidgetArtwork: View {
    let fileName: String?
    let side: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let fileName, let image = loadArtwork(fileName: fileName) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(
                        colors: [Color(red: 0.18, green: 0.47, blue: 0.93), Color(red: 0.06, green: 0.27, blue: 0.68)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.42, weight: .semibold))
                        .foregroundColor(.white.opacity(0.92))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Color.white.opacity(0.75), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 4, x: 0, y: 2)
    }

    private func loadArtwork(fileName: String) -> UIImage? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: MusicIslandConfig.appGroupID
        ) else { return nil }
        let url = container
            .appendingPathComponent(MusicIslandConfig.artworkFolder, isDirectory: true)
            .appendingPathComponent(fileName)
        return UIImage(contentsOfFile: url.path)
    }
}

private struct SmallTodayWidgetView: View {
    let snapshot: TodayWidgetSnapshot
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                WidgetArtwork(fileName: snapshot.artworkFileName, side: 34, corner: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(snapshot.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(TodayWidgetPalette.ink)
                        .lineLimit(1)
                    Text(snapshot.artist)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(TodayWidgetPalette.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)

            Text(snapshot.currentText(at: date))
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(TodayWidgetPalette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .multilineTextAlignment(.leading)

            Text(snapshot.nextText(at: date) ?? " ")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(TodayWidgetPalette.secondary.opacity(0.86))
                .lineLimit(1)

            WidgetProgressBar(snapshot: snapshot, date: date)
        }
        .padding(12)
    }
}

private struct MediumTodayWidgetView: View {
    let snapshot: TodayWidgetSnapshot
    let date: Date

    var body: some View {
        HStack(alignment: .center, spacing: 13) {
            WidgetArtwork(fileName: snapshot.artworkFileName, side: 86, corner: 16)
            VStack(alignment: .leading, spacing: 4) {
                Text(snapshot.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(TodayWidgetPalette.ink)
                    .lineLimit(1)
                Text(snapshot.artist)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(TodayWidgetPalette.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(snapshot.currentText(at: date))
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(TodayWidgetPalette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Text(snapshot.nextText(at: date) ?? " ")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(TodayWidgetPalette.secondary.opacity(0.86))
                    .lineLimit(1)
                Spacer(minLength: 2)
                WidgetProgressBar(snapshot: snapshot, date: date)
            }
        }
        .padding(14)
    }
}

private struct AccessoryRectangularTodayView: View {
    let snapshot: TodayWidgetSnapshot
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "music.note")
                    .font(.system(size: 11, weight: .bold))
                Text(snapshot.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundColor(.white.opacity(0.86))

            Text(snapshot.currentText(at: date))
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.75)

            Text(snapshot.nextText(at: date) ?? snapshot.artist)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.white.opacity(0.68))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WidgetProgressBar: View {
    let snapshot: TodayWidgetSnapshot
    let date: Date

    var body: some View {
        VStack(spacing: 3) {
            if snapshot.isPlaying, snapshot.duration > 0 {
                ProgressView(timerInterval: snapshot.timelineStart...snapshot.timelineEnd, countsDown: false)
                    .progressViewStyle(.linear)
                    .tint(TodayWidgetPalette.accent)
                    .frame(height: 3)
            } else {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(TodayWidgetPalette.ink.opacity(0.12))
                        Capsule()
                            .fill(TodayWidgetPalette.accent)
                            .frame(width: max(2, proxy.size.width * snapshot.progress(at: date)))
                    }
                }
                .frame(height: 3)
            }

            HStack(spacing: 4) {
                if snapshot.isPlaying, snapshot.duration > 0 {
                    Text(timerInterval: snapshot.timelineStart...snapshot.timelineEnd,
                         pauseTime: nil, countsDown: false, showsHours: false)
                        .fixedSize()
                } else {
                    Text(Self.clock(snapshot.elapsed(at: date)))
                }
                Spacer(minLength: 0)
                Text("/ \(Self.clock(snapshot.duration))")
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(TodayWidgetPalette.secondary)
            .monospacedDigit()
        }
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct EmptyTodayWidgetView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note.list")
                .font(.system(size: 28, weight: .semibold))
                .foregroundColor(TodayWidgetPalette.accent)
            Text("暂无正在播放")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(TodayWidgetPalette.ink)
            Text("轻点打开 MusicIsland 播放并刷新歌词")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(TodayWidgetPalette.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(12)
    }
}
