//
//  ThemeStyles.swift
//  MusicIsland · Live Activity Widget Extension
//
//  两套风格（胶片沙龙 / 液态玻璃）的背景 / 装饰层（ThemeSurface）与统一字体构建（Typography）。
//  颜色只从 IslandStyles.palette(theme) 取，Widget 侧不自行发明颜色。
//  字体一律用 UIFont 构建，SwiftUI 侧以 Font(uiFont) 渲染，
//  保证「宽度测量」与「实际渲染」同源（见 MarqueeText）。
//

import SwiftUI
import UIKit

// MARK: - 字体

enum Typography {

    /// Font.Weight -> UIFont.Weight 映射。
    static func weight(_ weight: Font.Weight) -> UIFont.Weight {
        switch weight {
        case .ultraLight: return .ultraLight
        case .thin:       return .thin
        case .light:      return .light
        case .regular:    return .regular
        case .medium:     return .medium
        case .semibold:   return .semibold
        case .bold:       return .bold
        case .heavy:      return .heavy
        case .black:      return .black
        default:          return .regular
        }
    }

    /// 用 palette 的衬线倾向与标题字重构建 UIFont。
    static func uiFont(
        palette: IslandPalette,
        size: CGFloat,
        weight: Font.Weight? = nil
    ) -> UIFont {
        let resolved: UIFont.Weight = weight.map { Self.weight($0) } ?? Self.weight(palette.strongWeight)
        guard palette.serif else {
            return UIFont.systemFont(ofSize: size, weight: resolved)
        }
        let base = UIFont.systemFont(ofSize: size, weight: resolved)
        let descriptor = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        return UIFont(descriptor: descriptor, size: size)
    }

    /// SwiftUI 渲染用字体，与测量用的 UIFont 同源。
    static func font(
        palette: IslandPalette,
        size: CGFloat,
        weight: Font.Weight? = nil
    ) -> Font {
        Font(uiFont(palette: palette, size: size, weight: weight))
    }
}

// MARK: - 主题背景与装饰层

struct ThemeSurface: View {

    let theme: IslandTheme
    let palette: IslandPalette

    var body: some View {
        ZStack {
            backgroundFill
            decorations
            innerBorder
        }
        .clipShape(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
        )
    }

    // 背景：竖向三段渐变（胶片沙龙暖褐 / 液态玻璃冷蓝）。
    private var backgroundFill: some View {
        LinearGradient(
            colors: palette.fill,
            startPoint: .top,
            endPoint: .bottom
        )
    }

    @ViewBuilder
    private var decorations: some View {
        switch theme {
        case .cine:  cineDecorations
        case .glass: glassDecorations
        }
    }

    // 胶片沙龙：上下遮幅线 + 四角暗角 + 琥珀内描边。
    @ViewBuilder
    private var cineDecorations: some View {
        ZStack {
            RadialGradient(
                colors: [Color.clear, Color.black.opacity(0.55)],
                center: .center,
                startRadius: 24,
                endRadius: 170
            )
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(height: 0.5)
                    .padding(.top, 7)
                Spacer()
                Rectangle()
                    .fill(Color.black.opacity(0.50))
                    .frame(height: 0.5)
                    .padding(.bottom, 7)
            }
        }
    }

    // 液态玻璃：左上 45° 高光斑 + 反光斜条 + 内层高光高亮线。
    @ViewBuilder
    private var glassDecorations: some View {
        ZStack {
            Ellipse()
                .fill(Color.white.opacity(0.10))
                .frame(width: 120, height: 58)
                .rotationEffect(.degrees(45))
                .offset(x: -62, y: -32)
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0),
                            Color.white.opacity(0.03),
                            Color.white.opacity(0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 26)
                .rotationEffect(.degrees(15))
            RoundedRectangle(
                cornerRadius: palette.cornerRadius - 2,
                style: .continuous
            )
            .stroke(palette.strokeTop, lineWidth: 1)
            .padding(2)
        }
    }

    // 内描边：cine 用琥珀色，glass 用顶部高光→底部暗边渐变。
    @ViewBuilder
    private var innerBorder: some View {
        switch theme {
        case .cine:
            RoundedRectangle(
                cornerRadius: palette.cornerRadius,
                style: .continuous
            )
            .stroke(palette.accent.opacity(0.45), lineWidth: 1)
        case .glass:
            RoundedRectangle(
                cornerRadius: palette.cornerRadius,
                style: .continuous
            )
            .stroke(
                LinearGradient(
                    colors: [palette.strokeTop, palette.strokeBottom],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
        }
    }
}

// MARK: - 封面缩略图（App Group 容器读取，失败退化为色块 + 音符）

struct ArtworkThumb: View {

    let state: LyricsActivityAttributes.ContentState
    let size: CGFloat
    let cornerRadius: CGFloat

    private let image: UIImage?

    init(
        state: LyricsActivityAttributes.ContentState,
        size: CGFloat,
        cornerRadius: CGFloat
    ) {
        self.state = state
        self.size = size
        self.cornerRadius = cornerRadius
        self.image = Self.load(fileName: state.artworkFileName)
    }

    private var palette: IslandPalette {
        IslandStyles.palette(state.theme)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(palette.accent.opacity(0.18))
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundColor(palette.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }

    private static func load(fileName: String?) -> UIImage? {
        guard let fileName, !fileName.isEmpty else { return nil }
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: MusicIslandConfig.appGroupID
        ) else { return nil }
        let url = container
            .appendingPathComponent(MusicIslandConfig.artworkFolder)
            .appendingPathComponent(fileName)
        return UIImage(contentsOfFile: url.path)
    }
}
