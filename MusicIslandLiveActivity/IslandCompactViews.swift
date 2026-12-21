//
//  IslandCompactViews.swift
//  MusicIsland · Live Activity Widget Extension
//
//  灵动岛紧凑态（v1.4，吸收「灵动歌词」：左歌词 + 右封面，去掉旧波形）：
//  - compactLeading ：当前句的「步进窗口」——每 0.9s 向右步进 1 个字（Live Activity 不支持连续跑马灯，
//                     由 TimelineView 每秒本地重算，不需要 App 额外推送），尾部截断。
//  - compactTrailing：26pt 封面缩略图（内嵌 artworkData 优先）。
//  - minimal        ：29pt 圆形封面 + 外圈强调蓝进度环。
//  灵动岛为系统黑底：文字一律白色（主白 / 淡句白 58%）。
//

import SwiftUI

// MARK: - 紧凑态 · 左侧：当前句步进窗口

struct IslandCompactLeading: View {

    let state: LyricsActivityAttributes.ContentState
    /// 受限宽度（双活动并存 / 横屏）时由自适应包装层压到 2 字 / 30pt。
    var maxChars: Int = 3
    var maxWidth: CGFloat = 44

    var body: some View {
        // v1.7：灵动岛紧凑区左侧可用宽度只有约 36–44pt，7 个字（≈95pt）会被系统裁掉；
        // 改成 3 字步进窗 + 紧凑宽度上限，确保不展开时也能看到当前句在滚动。
        // TimelineView 用 context.date 本地步进；App 心跳推送会兜底刷新。
        TimelineView(.periodic(from: Date(), by: 0.5)) { timeline in
            Text(LyricTimeline.compactSnippet(state: state, at: timeline.date, maxChars: maxChars))
                .font(Typography.onBlack(size: 13, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.96))
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.72)
                .frame(maxWidth: maxWidth, alignment: .leading)
        }
    }
}

// MARK: - iOS 27+ 受限宽度自适应（双 Live Activity 并存 / 横屏时系统压缩岛宽）
// isDynamicIslandLimitedInWidth 实际可用性为 iOS 27.0+（Apple 文档核实），该环境键只存在于 iOS 27 SDK 头文件。
// 关键：compiler 版本门控（≥6.3 阈值）只判断 Swift 编译器版本，无法隐藏「SDK 里不存在的符号」——
//   Xcode 26.6（Swift 6.3 编译器 + iOS 26.5 SDK）下仍会编译该键并报「no exact matches / cannot infer key path」。
// 因此改用自定义编译条件 MUSICISLAND_IOS27_SDK 门控：默认不定义 → 整段排除，任何 iOS 26 SDK 都能编译；
//   待用 iOS 27 SDK 构建时，在 SWIFT_ACTIVE_COMPILATION_CONDITIONS 追加 MUSICISLAND_IOS27_SDK 即启用。
// 未启用时回退固定 3 字/44pt 紧凑窗（IslandCompactLeading），核心左句显示不受影响；
//   用户当前 iOS 26 设备本就不触发该 iOS 27 API，固定窗即为其实际运行路径。

/// Apple「Displaying live data with Live Activities」：新机型可同时显示两个实时活动，
/// 其余机型两个都极简化；受限宽度环境值 isDynamicIslandLimitedInWidth 为真时
/// 必须主动压字数与封面尺寸，否则文字会被系统裁没（build-127 真机「只有封面没歌词」的成因之一）。
#if MUSICISLAND_IOS27_SDK
@available(iOS 27.0, *)
struct IslandAdaptiveLeading: View {
    let state: LyricsActivityAttributes.ContentState
    @Environment(\.isDynamicIslandLimitedInWidth) private var limitedWidth

    var body: some View {
        IslandCompactLeading(
            state: state,
            maxChars: limitedWidth ? 2 : 3,
            maxWidth: limitedWidth ? 30 : 44
        )
    }
}

@available(iOS 27.0, *)
struct IslandAdaptiveTrailing: View {
    let state: LyricsActivityAttributes.ContentState
    @Environment(\.isDynamicIslandLimitedInWidth) private var limitedWidth

    var body: some View {
        ArtworkThumb(state: state, size: limitedWidth ? 22 : 26, cornerRadius: limitedWidth ? 7 : 8)
    }
}
#endif

// MARK: - 紧凑态 · 右侧：封面缩略图

struct IslandCompactTrailing: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        ArtworkThumb(state: state, size: 26, cornerRadius: 8)
    }
}

// MARK: - 极简态：封面圆片 + 进度环

struct IslandMinimal: View {

    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 0.5)) { timeline in
            content(now: timeline.date)
        }
    }

    private func content(now: Date) -> some View {
        let progress = state.progress(at: now)
        // 极简态只剩一个圆片（多活动并存时可能被降级到这里）：不能只放封面，
        // 叠一个 2 字歌词窗口，至少让用户看到当前句在推进，而不是误以为没有歌词。
        let snippet = LyricTimeline.compactSnippet(state: state, at: now, maxChars: 2)
        return ZStack {
            ArtworkThumb(state: state, size: 24, cornerRadius: 12)
                .overlay(Color.black.opacity(0.46).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
            if !snippet.isEmpty {
                Text(snippet)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    // v1.7.2：禁止被 29pt 容器压成单字或省略号，2 字窗口必须完整可见。
                    .fixedSize(horizontal: true, vertical: false)
                    .shadow(color: Color.black.opacity(0.9), radius: 2, x: 0, y: 0)
            }
            Circle()
                .stroke(Color.white.opacity(0.22), lineWidth: 2)
            Circle()
                .trim(from: 0, to: max(0.02, progress))
                .stroke(IslandColors.accent, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 29, height: 29)
    }
}