//
//  IslandCompactViews.swift
//  MusicIsland · Live Activity Widget Extension
//
//  灵动岛紧凑态（v1.4，吸收「灵动歌词」：左歌词 + 右封面，去掉旧波形）：
//  - compactLeading ：当前句的「步进窗口」——每 0.9s 向右步进 1 个字（Live Activity 不支持连续跑马灯，
//                     由 TimelineView 每秒本地重算，不需要 App 额外推送），尾部截断。
//  - compactTrailing：26pt 封面缩略图（内嵌 artworkData 优先）。
//  - minimal        ：29pt 圆形封面 + 外圈强调蓝进度环。
//  灵动岛为系统黑底：文字一律白色（主白 / 淡句白 58%）。
//

import SwiftUI

// MARK: - 紧凑态 · 左侧：当前句步进窗口

struct IslandCompactLeading: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        TimelineView(.periodic(from: state.anchorDate, by: 1.0)) { timeline in
            Text(LyricTimeline.compactSnippet(state: state, at: timeline.date, maxChars: 7))
                .font(Typography.onBlack(size: 13.5, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.94))
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: 96, alignment: .leading)
        }
    }
}

// MARK: - 紧凑态 · 右侧：封面缩略图

struct IslandCompactTrailing: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        ArtworkThumb(state: state, size: 26, cornerRadius: 8)
    }
}

// MARK: - 极简态：封面圆片 + 进度环

struct IslandMinimal: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        TimelineView(.periodic(from: state.anchorDate, by: 1.0)) { timeline in
            let progress = state.progress(at: timeline.date)
            ZStack {
                ArtworkThumb(state: state, size: 24, cornerRadius: 12)
                Circle()
                    .stroke(Color.white.opacity(0.22), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: max(0.02, progress))
                    .stroke(IslandColors.accent, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 29, height: 29)
        }
    }
}