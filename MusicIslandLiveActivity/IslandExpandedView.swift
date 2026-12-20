//
//  IslandExpandedView.swift
//  MusicIsland · Live Activity Widget Extension
//
//  灵动岛长条展开态（SPEC 5.1）：
//  - 左：44×44 封面（无封面退化为 accent 色块 + 音符）
//  - 中：歌名（13pt 粗）/ 当前句（16pt 单行滚动）/ 下一句（12pt 次色截断）
//  - 右：当前时间；底部 2pt 进度条（accent 12pt 发光）+ 剩余时间
//  - 背景由 ThemeSurface 按两套风格（胶片沙龙 / 液态玻璃）绘制，整体留白 14pt，keyline 宽度 0。
//
//  区域拆分：DynamicIslandExpandedRegion 的 leading / center / trailing / bottom
//  分别由 IslandExpandedArtwork / IslandExpandedText / IslandExpandedClock /
//  IslandExpandedProgress 提供；IslandExpandedView 为完整组合，供复用与预览。
//

import SwiftUI

// MARK: - 展开态：封面

struct IslandExpandedArtwork: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        ArtworkThumb(state: state, size: 44, cornerRadius: 10)
    }
}

// MARK: - 展开态：歌名 / 当前句 / 下一句

struct IslandExpandedText: View {

    let state: LyricsActivityAttributes.ContentState

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        // 1s 节拍驱动行切换与进度；滚动本身由 MarqueeText 的 0.1s 节拍负责。
        TimelineView(.periodic(from: state.anchorDate, by: 1.0)) { timeline in
            let now = timeline.date
            let currentText = LyricTimeline.currentText(state: state, at: now)
            let nextText = LyricTimeline.nextText(state: state, at: now)
            let playhead = playhead(at: now)

            VStack(alignment: .leading, spacing: 4) {
                Text(state.title)
                    .font(Typography.font(palette: palette, size: 13))
                    .foregroundColor(palette.primary)
                    .lineLimit(1)

                MarqueeText(
                    text: currentText,
                    uiFont: Typography.uiFont(
                        palette: palette,
                        size: 16,
                        weight: .regular
                    ),
                    color: palette.primary,
                    playhead: playhead,
                    speed: state.theme.marqueeSpeed,
                    gap: 24,
                    mode: .pixel(tick: 0.1)
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                if let nextText, !nextText.isEmpty {
                    Text(nextText)
                        .font(Typography.font(
                            palette: palette,
                            size: 12,
                            weight: .regular
                        ))
                        .foregroundColor(palette.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func playhead(at now: Date) -> Date {
        guard let index = LyricTimeline.currentIndex(state: state, at: now) else {
            return state.anchorDate
        }
        return LyricTimeline.lineStartDate(state: state, index: index)
    }
}

// MARK: - 展开态：右上角当前时间

struct IslandExpandedClock: View {

    let state: LyricsActivityAttributes.ContentState

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        TimelineView(.periodic(from: state.anchorDate, by: 1.0)) { timeline in
            Text(LyricsTimeFormat.clock(state.elapsed(at: timeline.date)))
                .font(Typography.font(
                    palette: palette,
                    size: 12,
                    weight: .regular
                ))
                .foregroundColor(palette.secondary)
        }
    }
}

// MARK: - 展开态：底部进度条 + 剩余时间

struct IslandExpandedProgress: View {

    let state: LyricsActivityAttributes.ContentState

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        TimelineView(.periodic(from: state.anchorDate, by: 1.0)) { timeline in
            let now = timeline.date
            let progress = state.progress(at: now)
            let remaining = max(0, state.duration - state.elapsed(at: now))

            HStack(spacing: 10) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.faint)
                        Capsule()
                            .fill(palette.accent)
                            .frame(width: proxy.size.width * progress)
                            .shadow(
                                color: palette.accent.opacity(0.5),
                                radius: 6,
                                x: 0,
                                y: 0
                            )
                    }
                }
                .frame(height: 2)

                Text(LyricsTimeFormat.clock(remaining))
                    .font(Typography.font(
                        palette: palette,
                        size: 11,
                        weight: .regular
                    ))
                    .foregroundColor(palette.secondary)
            }
        }
    }
}

// MARK: - 展开态完整组合

struct IslandExpandedView: View {

    let state: LyricsActivityAttributes.ContentState

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        HStack(spacing: 10) {
            IslandExpandedArtwork(state: state)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    IslandExpandedText(state: state)
                    Spacer(minLength: 8)
                    IslandExpandedClock(state: state)
                }
                IslandExpandedProgress(state: state)
            }
        }
        .padding(14)
        .background(ThemeSurface(theme: state.theme, palette: palette))
    }
}
