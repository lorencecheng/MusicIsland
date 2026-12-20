//
//  IslandCompactViews.swift
//  MusicIsland · Live Activity Widget Extension
//
//  灵动岛紧凑态三块（SPEC 5.2）：
//  - compactLeading ：20×20 封面（圆角 6），播放中右上角 3pt accent 圆点；
//                     无封面则退化为 accent 音符。
//  - compactTrailing：12pt 进度环（Circle().trim，stroke 2pt，accent），环内 7pt 音符。
//  - minimal        ：4 根 1.5pt 竖条波形，高度按时间正弦变化（±20% 幅度），
//                     TimelineView 驱动，accent 色。
//

import SwiftUI

// MARK: - 紧凑态 · 左侧

struct IslandCompactLeading: View {

    let state: LyricsActivityAttributes.ContentState

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ArtworkThumb(state: state, size: 20, cornerRadius: 6)
            if state.isPlaying {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 3, height: 3)
                    .offset(x: 2, y: -2)
            }
        }
    }
}

// MARK: - 紧凑态 · 右侧

struct IslandCompactTrailing: View {

    let state: LyricsActivityAttributes.ContentState

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        TimelineView(.periodic(from: state.anchorDate, by: 1.0)) { timeline in
            ringProgress(progress: state.progress(at: timeline.date))
        }
    }

    private func ringProgress(progress: Double) -> some View {
        ZStack {
            Circle()
                .stroke(palette.faint, lineWidth: 1.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(palette.accent, lineWidth: 2)
                .rotationEffect(.degrees(-90))
            Image(systemName: "music.note")
                .font(.system(size: 7, weight: .semibold))
                .foregroundColor(palette.accent)
        }
        .frame(width: 12, height: 12)
    }

}

// MARK: - 最小态 · 波形

struct IslandMinimal: View {

    let state: LyricsActivityAttributes.ContentState

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        // 0.1s 节拍驱动波形高度；系统节流时节拍可能被拉慢，幅度曲线保持可读。
        TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    let t = timeline.date.timeIntervalSince1970
                    let phase = Double(index) * 0.9
                    let ratio = 1 + 0.2 * sin(t * 2.4 + phase)
                    Rectangle()
                        .fill(palette.accent)
                        .frame(width: 1.5, height: 5 * ratio)
                }
            }
        }
    }
}
