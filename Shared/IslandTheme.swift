//
//  IslandTheme.swift
//  MusicIsland · Shared
//
//  v1.4 起全 App 只保留唯一风格「苹果白色玻璃」（whiteGlass）：明亮通透的系统 Liquid Glass，
//  玻璃只用于浮动功能层（底部胶囊栏、锁屏卡片）；大标题 / 封面 / 歌词直接落在浅色光晕底上。
//  旧版本写下的 cine / glass / felt / mono 一律安全回退到 whiteGlass，不让活动状态解码失败。
//  只做色彩 / 字体 / 描边等「可序列化」的描述，具体装饰由 Widget 侧的 ThemeStyles 绘制。
//

import Darwin
import Foundation
import SwiftUI

// MARK: - 风格枚举

public enum IslandTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case whiteGlass

    public var id: String { rawValue }

    /// 从持久化字符串还原风格；无法识别（含 v1.2 的 felt / mono、v1.3 的 cine / glass）时回退到唯一主题。
    public init(stored: String?) {
        self = stored.flatMap(IslandTheme.init(rawValue:)) ?? .fallback
    }

    /// 宽容解码：ContentState 里可能残留旧风格 rawValue，解码失败不能让整个 Live Activity 状态失效。
    public init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = IslandTheme(rawValue: raw) ?? .fallback
    }

    /// 唯一主题。
    public static let fallback: IslandTheme = .whiteGlass

    public var displayName: String { "苹果白色玻璃" }

    public var subtitle: String { "明亮通透 · 系统级玻璃材质" }

    public var symbolName: String { "sun.max.fill" }

    public var swatch: Color { IslandStyles.palette(self).accent }

    /// 紧凑态歌词步进速度（pt/s）。
    public var marqueeSpeed: CGFloat { 30 }
}

// MARK: - 调色板

/// 一套风格的渲染参数。Widget 侧只读这些值，不自行发明颜色。
public struct IslandPalette {
    /// 背景渐变（浅色光晕底：顶 → 底）
    public let fill: [Color]
    /// 主题强调色（进度条、主按钮、极简态进度环）
    public let accent: Color
    /// 主文字色（墨色）
    public let primary: Color
    /// 次文字色（歌手名、相邻句）——浅底上 ≥4.5:1
    public let secondary: Color
    /// 极弱元素（未播放进度、分隔线）
    public let faint: Color
    /// 描边色（上/下），用于模拟玻璃高光与暗边
    public let strokeTop: Color
    /// 描边色（上/下）
    public let strokeBottom: Color
    /// 圆角
    public let cornerRadius: CGFloat
    /// 是否使用衬线体（白玻璃：否，统一 SF 系统字）
    public let serif: Bool
    /// 标题字重
    public let strongWeight: Font.Weight
}

public enum IslandStyles {

    public static func palette(_ theme: IslandTheme) -> IslandPalette {
        IslandPalette(
            fill: [
                Color(red: 0.985, green: 0.990, blue: 1.000),
                Color(red: 0.945, green: 0.960, blue: 0.985),
                Color(red: 0.905, green: 0.925, blue: 0.960)
            ],
            accent: Color(red: 0.000, green: 0.443, blue: 0.925),
            primary: Color(red: 0.043, green: 0.051, blue: 0.071),
            secondary: Color(red: 0.373, green: 0.420, blue: 0.478),
            faint: Color(red: 0.043, green: 0.051, blue: 0.071).opacity(0.12),
            strokeTop: Color.white.opacity(0.95),
            strokeBottom: Color(red: 0.043, green: 0.051, blue: 0.071).opacity(0.08),
            cornerRadius: 26,
            serif: false,
            strongWeight: .bold
        )
    }
}

// MARK: - App Group 常量（两个 target 共用）

public enum MusicIslandConfig {
    /// 默认 App Group，必须与两份 entitlements 保持一致（tools/check_project.py 会核对这一行）。
    public static let defaultAppGroupID = "group.com.lorence.musicisland"

    /// 运行时实际使用的 App Group（首选候选）。按优先级读取：
    /// 1. 本 bundle Info.plist 的 `MusicIslandAppGroup` —— CI 换 Bundle ID 或手动改 group 时注入；
    /// 2. **本进程已签名 entitlements 的 `com.apple.security.application-groups`**（v1.7.2 新增）——
    ///    自签工具把 group 改写成 `group.<原 id>.<TeamID>` 时，这里读到的是当前进程真实可用的 group；
    ///    App 与扩展各读自己的签名，不再依赖「只改主 App Info.plist」的 ALTAppGroups 注入；
    /// 3. AltStore / SideStore 自签时写入的 `ALTAppGroups`；
    /// 4. 默认值。
    ///
    /// 为什么需要这一层：用免费 Apple ID 在手机上自签时，签名工具不会沿用 IPA 里写死的 group 名，
    /// 而是注册一个带 Team ID 的新 group。直接读常量会拿不到容器，
    /// 主 App 写小组件快照 / 封面失败，扩展读不到，只能退化成「暂无正在播放」。
    /// 注意：`Bundle.main` 在两个 target 里各自指向自己的 bundle（App / .appex），互不影响。
    public static let appGroupID: String = {
        appGroupCandidates.first ?? defaultAppGroupID
    }()

    /// 所有可能用到的 App Group（去重、保序）。
    /// v1.7.2：主 App 写快照时逐个候选镜像（UserDefaults + 容器文件），扩展读取时逐个候选扫描取最新，
    /// 覆盖「签名工具改写了 group 名 / 只给主 App 注入 ALTAppGroups / 两边解析结果不一致」的场景。
    public static let appGroupCandidates: [String] = {
        var out: [String] = []
        func add(_ raw: String?) {
            guard let raw else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !out.contains(trimmed) else { return }
            out.append(trimmed)
        }
        let bundle = Bundle.main
        add(bundle.object(forInfoDictionaryKey: "MusicIslandAppGroup") as? String)
        for group in signedEntitlementGroups() { add(group) }
        if let altGroups = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            for group in altGroups { add(group) }
        }
        add(defaultAppGroupID)
        return out
    }()

    /// 读取本进程代码签名里的 App Group 列表（自签工具改写 group 名时以它为准）。
    /// v1.7.2 修订：Security.framework 的 SecTaskCreateFromSelf / SecTaskCopyValueForEntitlements
    /// 带 NS_EXTENSION_UNAVAILABLE 标注（APPLICATION_EXTENSION_API_ONLY=YES 的 appex 直接编译报 cannot find in scope，
    /// 见 build 9 首次 CI #228）。改为 dlopen + dlsym 在运行时取同一组符号：符号在系统 Security.framework 里真实存在，
    /// 主 App 与扩展都能调用；任何一步失败只返回 []，自动退回 Info 注入 / 默认 group，不影响编译与运行。
    private static func signedEntitlementGroups() -> [String] {
        typealias CreateFromSelfFn = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
        typealias CopyEntitlementsFn = @convention(c) (CFTypeRef, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFTypeRef>?
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY) else { return [] }
        defer { dlclose(handle) }
        guard let createSym = dlsym(handle, "SecTaskCreateFromSelf"),
              let copySym = dlsym(handle, "SecTaskCopyValueForEntitlements") else { return [] }
        let create = unsafeBitCast(createSym, to: CreateFromSelfFn.self)
        let copy = unsafeBitCast(copySym, to: CopyEntitlementsFn.self)
        guard let task = create(nil)?.takeRetainedValue() else { return [] }
        var error: Unmanaged<CFError>?
        guard let raw = copy(task, "com.apple.security.application-groups" as CFString, &error) else { return [] }
        let value = raw.takeRetainedValue()
        if let groups = value as? [String] { return groups }
        if let array = value as? NSArray { return array.compactMap { $0 as? String } }
        return []
    }
    /// 封面缓存子目录
    public static let artworkFolder = "Artwork"
    /// 当前风格在 App Group UserDefaults 里的 key
    public static let themeDefaultsKey = "island.theme"
    /// 滚动模式开关 key（true = 像素滚动，false = 静态淡出）
    public static let marqueeScrollKey = "island.marquee.scroll"
    /// 锁屏刷新键写入的「请求重载歌词」标记，App 回到前台 / 收到进程内通知时消费
    public static let refreshRequestKey = "island.refresh.requested"
    /// 歌词翻译开关（App 内译文副行 + 锁屏译文行）
    public static let translationKey = "island.translation.enabled"
    /// v1.6：歌词繁→简转换开关（默认开启；全端一致）。
    public static let simplifiedKey = "island.lyrics.simplified"
    /// v1.6：每首歌的歌词偏移（秒）持久化前缀，后接归一化「歌名|歌手」。
    public static let lyricOffsetPrefix = "island.lyric.offset."
}
