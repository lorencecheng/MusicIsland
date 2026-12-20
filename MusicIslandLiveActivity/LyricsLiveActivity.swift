//
//  LyricsLiveActivity.swift
//  MusicIsland · Live Activity Widget Extension
//
//  ActivityConfiguration 组装：
//  - 锁屏：LockScreenLyricsView
//  - 灵动岛展开态：leading 封面 / center 歌名+当前句+下一句 / trailing 时间 / bottom 进度
//  - 灵动岛紧凑态：compactLeading 封面点 / compactTrailing 进度环 / minimal 波形
//
//  所有颜色均来自 IslandStyles.palette(theme)；Widget 不发网络请求、
//  不做 @State 之外的持久化；刷新由 TimelineView 按 anchorDate/anchorElapsed 推导。
//

import ActivityKit
import WidgetKit
import SwiftUI

struct LyricsLiveActivity: Widget {

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            let palette = IslandStyles.palette(context.state.theme)

            LockScreenLyricsView(state: context.state)
                .activityBackgroundTint(palette.fill[0])
                .activitySystemActionForegroundColor(palette.accent)
        } dynamicIsland: { context in
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    IslandExpandedArtwork(state: context.state)
                }
                DynamicIslandExpandedRegion(.center) {
                    IslandExpandedText(state: context.state)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandExpandedClock(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandExpandedProgress(state: context.state)
                }
            } compactLeading: {
                IslandCompactLeading(state: context.state)
            } compactTrailing: {
                IslandCompactTrailing(state: context.state)
            } minimal: {
                IslandMinimal(state: context.state)
            }
            .widgetURL(URL(string: "musicisland://nowplaying"))
        }
    }
}
