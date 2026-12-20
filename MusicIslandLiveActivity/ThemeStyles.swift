//
//  ThemeStyles.swift
//  MusicIsland · Live Activity Widget Extension
//
//  v1.4 唯一主题「苹果白色玻璃」的渲染层：
//  - IslandColors：白玻璃在浅底（锁屏卡）与墨底（灵动岛）上的文字 / 强调色取值；
//  - Typography  ：统一用 UIFont 构建字体（与 MarqueeText 测量同源）；
//  - ThemeSurface：锁屏卡的白玻璃表面（半透明白 + 顶部高光 + 0.5pt 发丝描边）；
//  - ArtworkThumb：ContentState 内嵌缩略图优先 → App Group 文件 → 占位。
//  灵动岛本体恒为系统黑底（Apple 不允许改色），所以岛内一律用墨底白字的 IslandColors.onBlack*。
//

import SwiftUI
import UIKit

// MARK: - 颜色

enum IslandColors {
    /// 墨色主字 #0B0D12
    static let ink = Color(red: 0.043, green: 0.051, blue: 0.071)
    /// 次字 #5F6B7A（浅底 ≥4.5:1）
    static let inkSecondary = Color(red: 0.373, green: 0.420, blue: 0.478)
    /// 强调蓝 #0071EC（白字压其上 4.59:1）
    static let accent = Color(red: 0.000, green: 0.443, blue: 0.925)
    /// 灵动岛黑底上的文字：主白 / 淡句 58%（黑底上约 6.1:1）
    static let onBlackPrimary = Color.white
    static let onBlackSecondary = Color.white.opacity(0.58)
    static let onBlackMeta = Color.white.opacity(0.68)
    static let onBlackFaint = Color.white.opacity(0.22)
}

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

    /// 白玻璃统一 SF 系统字（圆体 / 衬线都不用于本主题）。
    static func uiFont(
        palette: IslandPalette,
        size: CGFloat,
        weight: Font.Weight? = nil
    ) -> UIFont {
        let resolved: UIFont.Weight = weight.map { Self.weight($0) } ?? Self.weight(palette.strongWeight)
        let base = UIFont.systemFont(ofSize: size, weight: resolved)
        // v1.7：锁屏卡接动态字体（UIFontMetrics），上限 1.6× 防止超大字号撑破卡片；
        // 灵动岛紧凑区走 onBlack 固定字号（岛内空间恒定，Apple 惯例不随动态字体缩放）。
        return UIFontMetrics.default.scaledFont(for: base, maximumPointSize: size * 1.6)
    }

    /// SwiftUI 渲染用字体，与测量用的 UIFont 同源。
    static func font(
        palette: IslandPalette,
        size: CGFloat,
        weight: Font.Weight? = nil
    ) -> Font {
        Font(uiFont(palette: palette, size: size, weight: weight))
    }

    /// 灵动岛墨底上的字体（不依赖 palette，恒为 SF）。
    static func onBlack(size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight)
    }
}

// MARK: - 锁屏卡的白玻璃表面

struct ThemeSurface: View {

    let theme: IslandTheme
    let palette: IslandPalette
    /// v1.6：封面缩略图（ContentState 内嵌），用于从封面取色做玻璃 tint 与顶部镜面高光。
    var artworkData: Data? = nil
    /// v1.7：深色模式优雅降级——深底白字玻璃变体（由锁屏视图按 colorScheme 传入）。
    var isDark: Bool = false

    private var coverTint: Color {
        guard let artworkData, let image = UIImage(data: artworkData), let cg = image.cgImage else {
            return Color(red: 1.0, green: 0.84, blue: 0.60)
        }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return Color(red: 1.0, green: 0.84, blue: 0.60) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Color(
            red: min(1.0, Double(pixel[0]) / 255.0 * 1.12 + 0.04),
            green: min(1.0, Double(pixel[1]) / 255.0 * 1.10 + 0.03),
            blue: min(1.0, Double(pixel[2]) / 255.0 * 1.10 + 0.04)
        )
    }

    var body: some View {
        ZStack {
            // 深色变体：先压一层墨底，再叠低透明度白玻璃，保证深壁纸/深色模式下文字对比度。
            if isDark {
                Color(red: 0.06, green: 0.07, blue: 0.09).opacity(0.78)
            }
            // 半透明白玻璃：让锁屏壁纸与封面色透上来（Liquid Glass 从背后内容取色）。
            LinearGradient(
                colors: isDark
                    ? [Color.white.opacity(0.16), Color.white.opacity(0.10), Color.white.opacity(0.07)]
                    : [Color.white.opacity(0.84), Color.white.opacity(0.68), Color.white.opacity(0.58)],
                startPoint: .top,
                endPoint: .bottom
            )
            // 随专辑封面取色的双光晕——每首歌的玻璃都带一点自己的颜色。
            RadialGradient(
                colors: [coverTint.opacity(0.30), Color.clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 250
            )
            RadialGradient(
                colors: [Color(red: 0.56, green: 0.72, blue: 1.0).opacity(0.22), Color.clear],
                center: .bottomTrailing,
                startRadius: 0,
                endRadius: 250
            )
            // 顶部镜面高光：模拟光线压在玻璃上缘的柔亮反射。
            LinearGradient(
                colors: [Color.white.opacity(isDark ? 0.14 : 0.62), Color.white.opacity(isDark ? 0.04 : 0.10), Color.clear],
                startPoint: .top,
                endPoint: .center
            )
            // 边缘折射光：上白下淡的 1pt 渐变描边 + 内圈 0.5pt 二次高光。
            RoundedRectangle(cornerRadius: palette.cornerRadius - 2, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: isDark
                            ? [Color.white.opacity(0.30), Color.white.opacity(0.10), Color.white.opacity(0.18)]
                            : [Color.white.opacity(0.98), palette.strokeTop.opacity(0.72), palette.strokeBottom.opacity(0.84)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .padding(1)
            RoundedRectangle(cornerRadius: palette.cornerRadius - 3, style: .continuous)
                .inset(by: 1.5)
                .stroke(Color.white.opacity(isDark ? 0.12 : 0.34), lineWidth: 0.5)
                .padding(1)
        }
        .clipShape(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
        )
        .shadow(color: coverTint.opacity(0.16), radius: 14, x: 0, y: 6)
    }
}

// MARK: - 封面缩略图（ContentState 内嵌优先，其次 App Group 容器，最后占位音符）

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
        // 优先用 ContentState 内嵌的缩略图（锁屏快照进程读不到 App Group 容器也能显示真封面）；
        // 内嵌数据缺失（超 4KB 被丢弃 / 旧版本状态）时退回读容器文件；再失败才用占位音符。
        if let data = state.artworkData, let inline = UIImage(data: data) {
            self.image = inline
        } else {
            self.image = Self.load(fileName: state.artworkFileName)
        }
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
                    .fill(IslandColors.accent.opacity(0.14))
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundColor(IslandColors.accent)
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