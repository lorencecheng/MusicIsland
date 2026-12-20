//
//  ThemeGalleryView.swift
//  MusicIsland · 主 App
//
//  两套风格（胶片沙龙 / 液态玻璃）的画廊：卡片内用 IslandStyles.palette 在 App 侧真实渲染迷你预览，
//  与 Widget 读同一份数据源，保证「预览所见」=「灵动岛所得」。
//  点选即写入 App Group UserDefaults，并由 Coordinator 同步更新进行中的活动。
//

import SwiftUI

struct ThemeGalleryView: View {

    let coordinator: LyricsCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("风格画廊")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.45))
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(IslandTheme.allCases) { theme in
                        themeCard(for: theme)
                    }
                }
            }
        }
    }

    // MARK: - 卡片

    private func themeCard(for theme: IslandTheme) -> some View {
        let palette = IslandStyles.palette(theme)
        let selected = coordinator.theme == theme

        return Button {
            coordinator.selectTheme(theme)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                previewMock(palette: palette)

                VStack(alignment: .leading, spacing: 3) {
                    Text(theme.displayName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Text(theme.subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.45))
                        .lineLimit(2)
                }
            }
            .frame(width: 168, alignment: .leading)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(selected ? palette.accent : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 迷你预览

    private func previewMock(palette: IslandPalette) -> some View {
        ZStack {
            mockBackground(palette: palette)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.accent.opacity(0.25))
                        .frame(width: 24, height: 24)
                    Text("歌名示例")
                        .font(mockFont(palette: palette, size: 13, weight: palette.strongWeight))
                        .foregroundColor(palette.primary)
                        .lineLimit(1)
                    Spacer()
                    Text("2:03")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(palette.secondary)
                }

                Text("当前句滚动预览")
                    .font(mockFont(palette: palette, size: 12, weight: .regular))
                    .foregroundColor(palette.primary.opacity(0.85))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    Rectangle()
                        .fill(palette.faint)
                        .frame(height: 2)
                    Rectangle()
                        .fill(palette.accent)
                        .frame(width: 40, height: 2)
                }
            }
            .padding(12)
        }
        .frame(height: 88)
        .clipShape(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                .stroke(palette.strokeTop, lineWidth: 1)
        )
    }

    private func mockBackground(palette: IslandPalette) -> some View {
        LinearGradient(
            colors: palette.fill,
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func mockFont(palette: IslandPalette, size: CGFloat, weight: Font.Weight) -> Font {
        palette.serif
            ? .system(size: size, weight: weight, design: .serif)
            : .system(size: size, weight: weight)
    }
}
