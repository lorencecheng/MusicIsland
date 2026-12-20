//
//  IslandTheme.swift
//  MusicIsland · Shared
//
//  两套视觉风格（胶片沙龙 / 液态玻璃）的唯一数据源：主 App 的风格画廊与 Live Activity 的实际渲染都读这里，
//  保证「预览所见」=「灵动岛所得」。
//  只做色彩 / 字体 / 描边等「可序列化」的描述，具体装饰由 Widget 侧的 ThemeStyles 绘制。
//

import Foundation
import SwiftUI

// MARK: - 风格枚举

public enum IslandTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case cine   // 胶片沙龙（默认）
    case glass  // 液态玻璃

    public var id: String { rawValue }

    /// 从持久化字符串还原风格，无法识别（含 v1.2 及以前写下的 "felt" / "mono"）时回退到 `fallback`。
    public init(stored: String?) {
        self = stored.flatMap(IslandTheme.init(rawValue:)) ?? .fallback
    }

    /// 宽容解码：Activity 的 ContentState 里可能残留旧风格 rawValue（"felt" / "mono"），
    /// 解码失败不能让整个 Live Activity 状态失效，一律回退为 `fallback`。
    public init(from decoder: Decoder) throws {
        // 任何形态的值（未知 rawValue、null、数字、嵌套结构）都不抛错，一律回退。
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = IslandTheme(rawValue: raw) ?? .fallback
    }

    /// 默认风格。旧版本可能持久化过已下线的 felt / mono，解码回退到这里。
    public static let fallback: IslandTheme = .cine

    public var displayName: String {
        switch self {
        case .cine:  return "胶片沙龙"
        case .glass: return "液态玻璃"
        }
    }

    public var subtitle: String {
        switch self {
        case .cine:  return "Kodak 暖调 · 衬线字 · 暗角胶片颗粒"
        case .glass: return "冷调深空 · 分层高光 · 玻璃描边"
        }
    }

    public var symbolName: String {
        switch self {
        case .cine:  return "film"
        case .glass: return "circle.hexagongrid.fill"
        }
    }

    public var swatch: Color { IslandStyles.palette(self).accent }

    /// 滚动速度（pt/s）。不同风格的字重与字距不同，速度也做微调。
    public var marqueeSpeed: CGFloat {
        switch self {
        case .cine:  return 27
        case .glass: return 30
        }
    }
}

// MARK: - 调色板

/// 一套风格的渲染参数。Widget 侧只读这些值，不自行发明颜色。
public struct IslandPalette {
    /// 背景渐变（2~3 个 stop，深 -> 更深）
    public let fill: [Color]
    /// 主题强调色（进度条、当前行高亮、波形）
    public let accent: Color
    /// 主文字色
    public let primary: Color
    /// 次文字色（歌手名、下一句）
    public let secondary: Color
    /// 极弱元素（未播放进度、分隔线）
    public let faint: Color
    /// 描边色（上/下），用于模拟玻璃高光与暗边
    public let strokeTop: Color
    public let strokeBottom: Color
    /// 圆角
    public let cornerRadius: CGFloat
    /// 是否使用衬线体
    public let serif: Bool
    /// 标题字重
    public let strongWeight: Font.Weight
}

public enum IslandStyles {

    public static func palette(_ theme: IslandTheme) -> IslandPalette {
        switch theme {
        case .cine:
            return IslandPalette(
                fill: [
                    Color(red: 0.13, green: 0.09, blue: 0.06),
                    Color(red: 0.07, green: 0.05, blue: 0.035),
                    Color(red: 0.02, green: 0.015, blue: 0.01)
                ],
                accent: Color(red: 0.93, green: 0.72, blue: 0.36),
                primary: Color(red: 0.97, green: 0.91, blue: 0.82),
                secondary: Color(red: 0.97, green: 0.91, blue: 0.82).opacity(0.55),
                faint: Color(red: 0.93, green: 0.72, blue: 0.36).opacity(0.22),
                strokeTop: Color.white.opacity(0.10),
                strokeBottom: Color.black.opacity(0.55),
                cornerRadius: 22,
                serif: true,
                strongWeight: .semibold
            )

        case .glass:
            return IslandPalette(
                fill: [
                    Color(red: 0.10, green: 0.14, blue: 0.20),
                    Color(red: 0.05, green: 0.08, blue: 0.12),
                    Color(red: 0.02, green: 0.03, blue: 0.05)
                ],
                accent: Color(red: 0.55, green: 0.86, blue: 1.0),
                primary: Color.white.opacity(0.96),
                secondary: Color.white.opacity(0.55),
                faint: Color(red: 0.55, green: 0.86, blue: 1.0).opacity(0.20),
                strokeTop: Color.white.opacity(0.28),
                strokeBottom: Color.white.opacity(0.04),
                cornerRadius: 24,
                serif: false,
                strongWeight: .bold
            )
        }
    }
}

// MARK: - App Group 常量（两个 target 共用）

public enum MusicIslandConfig {
    /// 默认 App Group，必须与两份 entitlements 保持一致（tools/check_project.py 会核对这一行）。
    public static let defaultAppGroupID = "group.com.lorence.musicisland"

    /// 运行时实际使用的 App Group。按优先级读取：
    /// 1. 本 bundle Info.plist 的 `MusicIslandAppGroup` —— CI 换 Bundle ID 或手动改 group 时注入；
    /// 2. AltStore / SideStore 自签时写入的 `ALTAppGroups` —— 它们会把 group 名改成 `group.<原 id>.<TeamID>`；
    /// 3. 默认值。
    ///
    /// 为什么需要这一层：用免费 Apple ID 在手机上自签时，签名工具不会沿用 IPA 里写死的 group 名，
    /// 而是注册一个带 Team ID 的新 group 并写进 Info.plist。直接读常量会拿不到容器，
    /// 主 App 写封面失败、Widget 读不到封面，只能退化成语义相同的强调色块。
    /// 注意：`Bundle.main` 在两个 target 里各自指向自己的 bundle（App / .appex），互不影响。
    public static let appGroupID: String = {
        let bundle = Bundle.main
        if let custom = bundle.object(forInfoDictionaryKey: "MusicIslandAppGroup") as? String {
            let trimmed = custom.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        if let altGroups = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
           let first = altGroups.first,
           !first.isEmpty {
            return first
        }
        return defaultAppGroupID
    }()
    /// 封面缓存子目录
    public static let artworkFolder = "Artwork"
    /// 当前风格在 App Group UserDefaults 里的 key
    public static let themeDefaultsKey = "island.theme"
    /// 滚动模式开关 key（true = 像素滚动，false = 静态淡出）
    public static let marqueeScrollKey = "island.marquee.scroll"
}
