//
//  LockScreenLyricsView.swift
//  MusicIsland · Live Activity Widget Extension
//
//  锁屏卡片（SPEC 5.3）：宽度自适应，高度由内容撑开（minHeight 132，实测约 164）。
//  左封面 56×56，右侧歌名 / 歌手；中间单行滚动当前句（17pt）；
//  最底进度条 + 时间。下一句以 12pt 次色单行截断显示在当前句下方。
//

import SwiftUI

struct LockScreenLyricsView: View {

    let state: LyricsActivityAttributes.ContentState

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        TimelineView(.periodic(from: state.anchorDate, by: 1.0)) { timeline in
            let now = timeline.date
            let currentText = LyricTimeline.currentText(state: state, at: now)
            let nextText = LyricTimeline.nextText(state: state, at: now)
            let playhead = playhead(at: now)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ArtworkThumb(state: state, size: 56, cornerRadius: 12)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(state.title)
                            .font(Typography.font(palette: palette, size: 15))
                            .foregroundColor(palette.primary)
                            .lineLimit(1)
                        Text(state.artist)
                            .font(Typography.font(
                                palette: palette,
                                size: 12,
                                weight: .regular
                            ))
                            .foregroundColor(palette.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }

                VStack(alignment: .leading, spacing: 4) {
                    MarqueeText(
                        text: currentText,
                        uiFont: Typography.uiFont(
                            palette: palette,
                            size: 17,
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

                progressRow(now: now)
            }
            .padding(16)
            .frame(minHeight: 132)
            .background(ThemeSurface(theme: state.theme, palette: palette))
        }
    }

    private func playhead(at now: Date) -> Date {
        guard let index = LyricTimeline.currentIndex(state: state, at: now) else {
            return state.anchorDate
        }
        return LyricTimeline.lineStartDate(state: state, index: index)
    }

    private func progressRow(now: Date) -> some View {
        let progress = state.progress(at: now)
        let remaining = max(0, state.duration - state.elapsed(at: now))
        return HStack(spacing: 10) {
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
