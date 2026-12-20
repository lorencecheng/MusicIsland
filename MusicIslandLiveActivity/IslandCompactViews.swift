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
        // v1.7：灵动岛紧凑区左侧可用宽度只有约 36–44pt，7 个字（≈95pt）会被系统裁掉；
        // 改成 3 字步进窗 + 紧凑宽度上限，确保不展开时也能看到当前句在滚动。
        // TimelineView 用 context.date 本地步进；App 心跳推送会兜底刷新。
        TimelineView(.periodic(from: Date(), by: 0.5)) { timeline in
            Text(LyricTimeline.compactSnippet(state: state, at: timeline.date, maxChars: 3))
                .font(Typography.onBlack(size: 13, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.96))
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.72)
                .frame(maxWidth: 44, alignment: .leading)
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
        TimelineView(.periodic(from: Date(), by: 0.5)) { timeline in
            content(now: timeline.date)
        }
    }

    private func content(now: Date) -> some View {
        let progress = state.progress(at: now)
        // 极简态只剩一个圆片（多活动并存时可能被降级到这里）：不能只放封面，
        // 叠一个 2 字歌词窗口，至少让用户看到当前句在推进，而不是误以为没有歌词。
        let snippet = LyricTimeline.compactSnippet(state: state, at: now, maxChars: 2)
        return ZStack {
            ArtworkThumb(state: state, size: 24, cornerRadius: 12)
                .overlay(Color.black.opacity(0.38).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
            if !snippet.isEmpty {
                Text(snippet)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .shadow(color: Color.black.opacity(0.9), radius: 2, x: 0, y: 0)
            }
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