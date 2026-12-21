//
//  LockScreenLyricsView.swift
//  MusicIsland · Live Activity Widget Extension
//
//  锁屏卡片（v1.7 · 只专注歌词）：
//  - 正上方 Apple Music 播放器已经显示封面 / 歌名 / 歌手 / 播放控制，这里不再重复，
//    卡片只放三行歌词：上一句（淡）/ 当前句（大字）/ 下一句（淡）。
//  - 底部一条极细进度线 + 弱化时间 + 右下角小刷新键（仅作兜底）。
//  - 时间/进度使用系统自走的 Text(timerInterval:) / ProgressView(timerInterval:)，
//    歌词行由 App 在当前句切换时主动 activity.update；锁屏卡直接渲染（v1.7.2 起不再包 TimelineView，
//    真机确认锁屏不执行 TimelineView，包裹会导致整卡空白）。
//  - 卡片不设固定 minHeight，高度随歌词收紧，底部留足内边距，避免时间被圆角裁切。
//

import AppIntents
import SwiftUI

struct LockScreenLyricsView: View {

    let state: LyricsActivityAttributes.ContentState
    /// 仅预览/测试可传入固定时刻；锁屏直接渲染时回退到求值瞬间的 Date()。
    var currentDateOverride: Date? = nil

    @Environment(\.colorScheme) private var colorScheme

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    /// v1.7 深色模式优雅降级：深色系统/深壁纸下切换为深底白字玻璃，对比度同标准。
    private var isDark: Bool { colorScheme == .dark }
    private var inkPrimary: Color { isDark ? .white : IslandColors.ink }
    private var inkSecondary: Color { isDark ? Color.white.opacity(0.72) : IslandColors.inkSecondary }

    var body: some View {
        let now = currentDateOverride ?? Date()
        let hasSynced = state.hasSyncedLyrics && !state.window.isEmpty
        let previousText = hasSynced ? LyricTimeline.previousText(state: state, at: now) : nil
        let currentText = LyricTimeline.currentText(state: state, at: now)
        // v1.7.2：无逐行歌词时给明确空态指引（不再出现任何空白卡）。
        let nextText = hasSynced ? LyricTimeline.nextText(state: state, at: now) : "打开 MusicIsland 匹配歌词"
        let elapsedText = LyricsTimeFormat.clock(state.elapsed(at: now))
        let remaining = max(0, state.duration - state.elapsed(at: now))

        VStack(alignment: .leading, spacing: 9) {
            lyricStack(previous: previousText, current: currentText, next: nextText)
            bottomRow(now: now, elapsedText: elapsedText, remaining: remaining)
        }
        .padding(.horizontal, 18)
        .padding(.top, 15)
        .padding(.bottom, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemeSurface(theme: state.theme, palette: palette, artworkData: state.artworkData, isDark: isDark))
    }

    // MARK: - 三行歌词：上一句淡 / 当前句亮 / 下一句淡

    private func lyricStack(previous: String?, current: String, next: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let previous, !previous.isEmpty {
                Text(previous)
                    .font(Typography.font(palette: palette, size: 12.5, weight: .medium))
                    .foregroundColor(inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Text(current.isEmpty ? "暂无歌词" : current)
                .font(Typography.font(palette: palette, size: 21, weight: .bold))
                .foregroundColor(inkPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.82)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.28), value: current)
            if let next, !next.isEmpty {
                Text(next)
                    .font(Typography.font(palette: palette, size: 12.5, weight: .medium))
                    .foregroundColor(inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("当前歌词：" + (current.isEmpty ? "暂无歌词" : current))
    }

    // MARK: - 底行：极细进度线 + 弱化时间 + 小刷新键

    private func bottomRow(now: Date, elapsedText: String, remaining: TimeInterval) -> some View {
        let progress = state.progress(at: now)
        // 系统自走时间轴：start = 歌曲 0:00 对应的墙钟时刻，end = 歌曲结束对应的墙钟时刻。
        let safeDuration = (state.duration.isFinite && state.duration > 0) ? state.duration : 0
        let safeAnchorElapsed = min(max(0, state.anchorElapsed), max(0, safeDuration))
        let start = state.anchorDate.addingTimeInterval(-safeAnchorElapsed)
        let end = state.anchorDate.addingTimeInterval(max(0.1, safeDuration - safeAnchorElapsed))
        let safeEnd = max(end, start.addingTimeInterval(0.1))

        return HStack(alignment: .center, spacing: 8) {
            if state.isPlaying, safeDuration > 0 {
                ProgressView(timerInterval: start...safeEnd, countsDown: false)
                    .progressViewStyle(.linear)
                    .tint(IslandColors.accent.opacity(0.86))
                    .frame(height: 1.5)
            } else {
                GeometryReader { proxy in
                    let width = proxy.size.width.isFinite ? max(0, proxy.size.width) : 0
                    let fill = width * CGFloat(max(0, min(progress, 1)))
                    ZStack(alignment: .leading) {
                        Capsule().fill(inkPrimary.opacity(isDark ? 0.16 : 0.10))
                        Capsule()
                            .fill(IslandColors.accent.opacity(0.86))
                            .frame(width: fill.isFinite ? max(1, min(fill, width > 0 ? width : 1)) : 1)
                    }
                }
                .frame(height: 1.5)
            }

            if state.isPlaying, safeDuration > 0 {
                HStack(spacing: 2) {
                    Text(timerInterval: start...safeEnd, pauseTime: nil, countsDown: false, showsHours: false)
                        .fixedSize()
                    Text(" · 剩 ")
                    Text(timerInterval: state.anchorDate...safeEnd, pauseTime: nil, countsDown: true, showsHours: false)
                        .fixedSize()
                }
                .font(Typography.font(palette: palette, size: 10.5, weight: .medium))
                .foregroundColor(inkSecondary.opacity(0.82))
                .monospacedDigit()
                .fixedSize()
            } else {
                Text("\(elapsedText) · 剩 \(LyricsTimeFormat.clock(remaining))")
                    .font(Typography.font(palette: palette, size: 10.5, weight: .medium))
                    .foregroundColor(inkSecondary.opacity(0.82))
                    .monospacedDigit()
                    .fixedSize()
            }

            // 右下角小刷新键：仅作兜底，视觉弱化；保持 28pt 可点区域。
            Button(intent: MusicIslandRefreshIntent()) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(inkSecondary.opacity(0.62))
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("重载歌词")
        }
    }
}
