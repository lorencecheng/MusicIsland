//
//  IslandExpandedView.swift
//  MusicIsland · Live Activity Widget Extension
//
//  灵动岛长按展开态（v1.4，吸收「灵动歌词」的三行结构）：
//  灵动岛本体恒为系统黑底，因此这里统一「墨底白字」：
//  - 顶行（leading/trailing）：22pt 封面 + 歌名·歌手 / 已播 · 总时长
//  - 中间（bottom）：上一句（白 58%）/ 当前句 18pt 加粗白 / 下一句（白 58%）
//  - 底部：三键播放控制 —— 上一首 / 暂停·播放 / 下一首（Button(intent:) + LiveActivityIntent）
//  所有文字由 ContentState 的 anchorDate / anchorElapsed 本地推导，TimelineView 每秒重算。
//

import AppIntents
import SwiftUI

// MARK: - 展开态：顶行左侧（封面 + 歌名）

struct IslandExpandedHeader: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 6) {
            ArtworkThumb(state: state, size: 22, cornerRadius: 6)
            Text(state.title.isEmpty ? "未知曲目" : state.title)
                .font(Typography.onBlack(size: 11, weight: .semibold))
                .foregroundColor(IslandColors.onBlackMeta)
                .lineLimit(1)
        }
    }
}

// MARK: - 展开态：顶行右侧（已播 / 总时长）

struct IslandExpandedClock: View {

    let state: LyricsActivityAttributes.ContentState

    @ViewBuilder
    var body: some View {
        let safeAnchorElapsed = min(max(0, state.anchorElapsed), max(0, state.duration))
        let start = state.anchorDate.addingTimeInterval(-safeAnchorElapsed)
        let end = max(state.anchorDate.addingTimeInterval(max(0.1, state.duration - safeAnchorElapsed)), start.addingTimeInterval(0.1))
        if state.isPlaying, state.duration > 0 {
            HStack(spacing: 2) {
                Text(timerInterval: start...end, pauseTime: nil, countsDown: false, showsHours: false)
                    .fixedSize()
                Text(" / \(LyricsTimeFormat.clock(state.duration))")
            }
            .font(Typography.onBlack(size: 11, weight: .semibold))
            .foregroundColor(IslandColors.onBlackMeta)
            .monospacedDigit()
            .fixedSize()
        } else {
            Text("\(LyricsTimeFormat.clock(state.elapsed(at: Date()))) / \(LyricsTimeFormat.clock(state.duration))")
                .font(Typography.onBlack(size: 11, weight: .semibold))
                .foregroundColor(IslandColors.onBlackMeta)
                .monospacedDigit()
                .fixedSize()
        }
    }
}

// MARK: - 展开态：三行歌词（上句淡 / 当前亮 / 下句淡）

struct IslandExpandedLyrics: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 0.5)) { timeline in
            lyrics(now: timeline.date)
        }
    }

    private func lyrics(now: Date) -> some View {
        let previousText = LyricTimeline.previousText(state: state, at: now)
        let currentText = LyricTimeline.currentText(state: state, at: now)
        let nextText = LyricTimeline.nextText(state: state, at: now)
        return VStack(spacing: 3) {
                Text(previousText?.isEmpty == false ? previousText! : " ")
                    .font(Typography.onBlack(size: 12.5, weight: .medium))
                    .foregroundColor(IslandColors.onBlackSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .center)

                Text(currentText.isEmpty ? "暂无歌词" : currentText)
                    .font(Typography.onBlack(size: 18, weight: .bold))
                    .foregroundColor(IslandColors.onBlackPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .frame(maxWidth: .infinity, alignment: .center)

                Text(nextText?.isEmpty == false ? nextText! : " ")
                    .font(Typography.onBlack(size: 12.5, weight: .medium))
                    .foregroundColor(IslandColors.onBlackSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: - 展开态：底部三键（上一首 / 暂停·播放 / 下一首）

struct IslandExpandedControls: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 26) {
            Button(intent: MusicIslandPreviousIntent()) {
                Image(systemName: "backward.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("上一首")

            Button(intent: MusicIslandPlayPauseIntent()) {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 48, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.isPlaying ? "暂停" : "播放")

            Button(intent: MusicIslandNextIntent()) {
                Image(systemName: "forward.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("下一首")
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: - 展开态完整组合（供预览 / 复用；实际由 DynamicIsland 的四个 Region 拼装）

struct IslandExpandedView: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center) {
                IslandExpandedHeader(state: state)
                Spacer(minLength: 8)
                IslandExpandedClock(state: state)
            }
            IslandExpandedLyrics(state: state)
            IslandExpandedControls(state: state)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
    }
}