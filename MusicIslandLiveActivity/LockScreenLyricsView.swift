//
//  LockScreenLyricsView.swift
//  MusicIsland · Live Activity Widget Extension
//
//  锁屏卡片（v1.4 白玻璃）：圆角 26 半透明白玻璃，墨色文字。
//  - 顶行：38pt 封面（ContentState 内嵌缩略图优先）+ 歌名 / 歌手 + 右上刷新键（重载歌词并重锚）
//  - 歌词：上一句（淡）→ 当前句 21pt 加粗 → 下一句（淡），淡句用 #3A4351 保证压壁纸仍 ≥4.5:1
//  - 底行：进度条 + 「已播 · 剩余」
//  时间全部由 ContentState.anchorDate / anchorElapsed 本地推导（TimelineView 每秒重算）。
//

import AppIntents
import SwiftUI

struct LockScreenLyricsView: View {

    let state: LyricsActivityAttributes.ContentState

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        TimelineView(.periodic(from: state.anchorDate, by: 1.0)) { timeline in
            let now = timeline.date
            let previousText = LyricTimeline.previousText(state: state, at: now)
            let currentText = LyricTimeline.currentText(state: state, at: now)
            let nextText = LyricTimeline.nextText(state: state, at: now)
            let elapsedText = LyricsTimeFormat.clock(state.elapsed(at: now))
            let remaining = max(0, state.duration - state.elapsed(at: now))

            VStack(alignment: .leading, spacing: 11) {
                header
                lyricStack(previous: previousText, current: currentText, next: nextText)
                progressRow(now: now, elapsedText: elapsedText, remaining: remaining)
            }
            .padding(.horizontal, 16)
            .padding(.top, 13)
            .padding(.bottom, 12)
            .frame(minHeight: 150)
            .background(ThemeSurface(theme: state.theme, palette: palette, artworkData: state.artworkData))
        }
    }

    // MARK: - 顶行

    private var header: some View {
        HStack(spacing: 10) {
            ArtworkThumb(state: state, size: 38, cornerRadius: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(state.title)
                    .font(Typography.font(palette: palette, size: 15, weight: .bold))
                    .foregroundColor(IslandColors.ink)
                    .lineLimit(1)
                Text(state.artist)
                    .font(Typography.font(palette: palette, size: 12, weight: .medium))
                    .foregroundColor(IslandColors.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)

            // 刷新键：重载歌词并重新锚定（LiveActivityIntent，App 进程内执行）
            Button(intent: MusicIslandRefreshIntent()) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(IslandColors.inkSecondary)
                    .frame(width: 30, height: 30)
                    .background(
                        Circle().fill(Color.white.opacity(0.55))
                    )
                    .overlay(
                        Circle().stroke(Color.white.opacity(0.8), lineWidth: 0.5)
                    )
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("重载歌词")
            .padding(.trailing, -7)
        }
    }

    // MARK: - 三行歌词：上一句淡 / 当前句亮 / 下一句淡

    private func lyricStack(previous: String?, current: String, next: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let previous, !previous.isEmpty {
                Text(previous)
                    .font(Typography.font(palette: palette, size: 12.5, weight: .medium))
                    .foregroundColor(IslandColors.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Text(current.isEmpty ? "暂无歌词" : current)
                .font(Typography.font(palette: palette, size: 21, weight: .bold))
                .foregroundColor(IslandColors.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.82)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.28), value: current)
            // 译文副行（App 内开启「歌词翻译」并已译好当前句时才出现）
            if let translation = state.translation, !translation.isEmpty {
                Text(translation)
                    .font(Typography.font(palette: palette, size: 13.5, weight: .medium))
                    .foregroundColor(IslandColors.inkSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let next, !next.isEmpty {
                Text(next)
                    .font(Typography.font(palette: palette, size: 12.5, weight: .medium))
                    .foregroundColor(IslandColors.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("当前歌词：\(current.isEmpty ? \"暂无歌词\" : current)")
    }

    // MARK: - 底行：进度条 + 时间

    private func progressRow(now: Date, elapsedText: String, remaining: TimeInterval) -> some View {
        let progress = state.progress(at: now)
        return HStack(spacing: 9) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(IslandColors.ink.opacity(0.14))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.30, green: 0.68, blue: 1.0), IslandColors.accent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(2, proxy.size.width * progress))
                        .shadow(color: IslandColors.accent.opacity(0.38), radius: 4, x: 0, y: 0)
                }
            }
            .frame(height: 2.5)

            Text("\(elapsedText) · 剩 \(LyricsTimeFormat.clock(remaining))")
                .font(Typography.font(palette: palette, size: 11.5, weight: .semibold))
                .foregroundColor(IslandColors.inkSecondary)
                .monospacedDigit()
                .fixedSize()
        }
    }
}