//
//  CarModeView.swift
//  MusicIsland · 主 App（v1.4）
//
//  「车载模式」——不依赖 CarPlay entitlement 的兜底方案：全屏黑底、超大字号歌词、防熄屏。
//  轻点屏幕：暂停 / 播放；左右滑：下一首 / 上一首；底部显示进度与译文（如已开启翻译）。
//  把手机横放在中控支架上即可当车载歌词屏使用。
//  （真正的 CarPlay 车载界面需要 Apple 审批的 com.apple.developer.carplay-audio entitlement，
//   免费自签无法获得；详见 docs/CARPLAY-AND-TRANSLATION.md。）
//

import SwiftUI
import MediaPlayer
import UIKit

struct CarModeView: View {

    let coordinator: LyricsCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var showHint = true

    private var player: MPMusicPlayerController {
        MPMusicPlayerController.systemMusicPlayer
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
                let snapshot = coordinator.monitor.snapshot
                let elapsed = snapshot?.playbackElapsed(at: timeline.date) ?? 0
                let texts = displayedLines(elapsed: elapsed)

                VStack(alignment: .leading, spacing: 0) {
                    // 顶栏：退出 + 歌名
                    HStack(spacing: 12) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(Color.white.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("退出车载模式")

                        VStack(alignment: .leading, spacing: 2) {
                            Text(snapshot?.title.isEmpty == false ? snapshot!.title : "未在播放")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(snapshot?.artist ?? "在 Apple Music 里播放歌曲后即可显示歌词")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(Color.white.opacity(0.60))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                    }

                    Spacer(minLength: 12)

                    // 上一句
                    if let previous = texts.previous {
                        Text(previous)
                            .font(.system(size: 26, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.58))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }

                    // 当前句：全屏最大字号
                    Text(texts.current.isEmpty ? "♪" : texts.current)
                        .font(.system(size: 54, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(3)
                        .minimumScaleFactor(0.38)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)

                    // 译文副行
                    if coordinator.translationEnabled,
                       let translated = coordinator.translations[texts.current],
                       !translated.isEmpty,
                       translated != texts.current {
                        Text(translated)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundColor(Color(red: 0.55, green: 0.78, blue: 1.0))
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .padding(.top, 12)
                    }

                    // 下一句
                    if let next = texts.next {
                        Text(next)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundColor(Color.white.opacity(0.58))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.top, 14)
                    }

                    Spacer(minLength: 16)

                    // 进度条 + 时间
                    VStack(spacing: 10) {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.22))
                                Capsule()
                                    .fill(Color(red: 0.0, green: 0.443, blue: 0.925))
                                    .frame(width: max(3, proxy.size.width * progress(snapshot: snapshot, elapsed: elapsed)))
                            }
                        }
                        .frame(height: 5)

                        HStack {
                            Text(LyricsTimeFormat.clock(elapsed))
                            Spacer()
                            Text(showHint ? "轻点暂停/播放 · 左右滑切歌" : "车载模式")
                            Spacer()
                            Text(LyricsTimeFormat.clock(snapshot?.duration ?? 0))
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(Color.white.opacity(0.62))
                    }
                }
                .padding(.horizontal, 34)
                .padding(.vertical, 18)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .contentShape(Rectangle())
        .onTapGesture {
            togglePlayback()
        }
        .gesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    if value.translation.width < -60 {
                        player.skipToNextItem()
                    } else if value.translation.width > 60 {
                        player.skipToPreviousItem()
                    }
                }
        )
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: - 播放控制

    private func togglePlayback() {
        if player.playbackState == .playing {
            player.pause()
        } else {
            player.play()
        }
    }

    private func progress(snapshot: TrackSnapshot?, elapsed: TimeInterval) -> Double {
        guard let snapshot, snapshot.duration > 0 else { return 0 }
        return min(max(elapsed / snapshot.duration, 0), 1)
    }

    // MARK: - 当前句 / 上一句 / 下一句

    private func displayedLines(elapsed: TimeInterval) -> (previous: String?, current: String, next: String?) {
        guard let lyrics = coordinator.lyrics, !lyrics.lines.isEmpty else {
            return (nil, "", nil)
        }
        let lines = lyrics.lines
        func blank(_ i: Int) -> Bool {
            lines[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        var index = lyrics.index(at: elapsed) ?? 0
        // 落在间奏空行：先回退到最近的非空句
        if blank(index) {
            var back = index - 1
            var found: Int?
            while back >= 0 {
                if !blank(back) { found = back; break }
                back -= 1
            }
            if let found {
                index = found
            } else {
                var forward = index
                while forward < lines.count && blank(forward) { forward += 1 }
                index = min(forward, lines.count - 1)
            }
        }
        let current = lines[index].text

        var previous: String?
        var back = index - 1
        while back >= 0 {
            if !blank(back) { previous = lines[back].text; break }
            back -= 1
        }
        var next: String?
        var forward = index + 1
        while forward < lines.count {
            if !blank(forward) { next = lines[forward].text; break }
            forward += 1
        }
        return (previous, current, next)
    }
}