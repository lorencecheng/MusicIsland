//
//  MarqueeText.swift
//  MusicIsland · Live Activity Widget Extension
//
//  单行滚动组件（SPEC 4.6）：
//  - 宽度测量与渲染同源：Typography 用 UIFont 构建，
//    渲染 Text(...).font(Font(uiFont))，测量用 NSString.size(withAttributes:)。
//  - 文本宽度 ≤ 容器宽：静止显示；否则双份文本 + HStack(gap) 位移，
//    offset = -(t * speed).truncatingRemainder(dividingBy: textWidth + gap)。
//  - 首尾各 12pt 渐变遮罩。
//  - pixel 模式用 TimelineView(.periodic) 按 tick 驱动；fade 模式只做淡入淡出兜底。
//  - 不使用 withAnimation(.repeatForever)（Widget 内不生效）。
//
//  注意：系统对 Live Activity 的 TimelineView 刷新存在节流，periodic 可能被降频；
//  0.1s 仅为目标节拍，降频时滚动会变慢，此时 fade 模式保持静态可读。
//

import SwiftUI
import UIKit

struct MarqueeText: View {

    enum MarqueeMode {
        /// 像素滚动：按 tick（秒）周期驱动位移。
        case pixel(tick: TimeInterval)
        /// 静态淡出兜底：不挂周期时钟，仅做内容切换淡入淡出。
        case fade
    }

    let text: String
    let uiFont: UIFont
    let color: Color
    /// 当前行开始时刻：换行后位移从 0 重新起滚。
    let playhead: Date
    /// 滚动速度 pt/s。
    let speed: CGFloat
    /// 两份文本之间的间距。
    let gap: CGFloat
    let mode: MarqueeMode

    var body: some View {
        GeometryReader { proxy in
            let containerWidth = proxy.size.width
            switch mode {
            case .pixel(let tick):
                TimelineView(.periodic(from: playhead, by: tick)) { timeline in
                    content(date: timeline.date, containerWidth: containerWidth)
                }
            case .fade:
                content(date: Date(), containerWidth: containerWidth)
            }
        }
        .frame(height: uiFont.lineHeight)
    }

    /// 文本宽度（与渲染同源测量）。
    private var textWidth: CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: uiFont]
        return (text as NSString).size(withAttributes: attributes).width
    }

    @ViewBuilder
    private func content(date: Date, containerWidth: CGFloat) -> some View {
        let source = text.isEmpty ? " " : text
        let measured = textWidth
        let shouldScroll = measured > containerWidth + 1
        let elapsed = max(0, date.timeIntervalSince(playhead))
        let total = measured + gap
        let offset: CGFloat = shouldScroll
            ? -(elapsed * speed).truncatingRemainder(dividingBy: total)
            : 0

        HStack(spacing: gap) {
            Text(source)
                .font(Font(uiFont))
                .foregroundColor(color)
                .lineLimit(1)
            if shouldScroll {
                Text(source)
                    .font(Font(uiFont))
                    .foregroundColor(color)
                    .lineLimit(1)
            }
        }
        .offset(x: offset)
        .frame(width: containerWidth, alignment: .leading)
        .mask(edgeMask)
        .contentTransition(.opacity)
    }

    /// 首尾 12pt 渐变遮罩：中间不透明，两侧渐隐。
    private var edgeMask: some View {
        HStack(spacing: 0) {
            LinearGradient(
                colors: [Color.clear, Color.black],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 12)
            Color.black
            LinearGradient(
                colors: [Color.black, Color.clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 12)
        }
    }
}
