//
//  LyricsLiveActivity.swift
//  MusicIsland · Live Activity Widget Extension
//
//  ActivityConfiguration 组装（v1.4 · 苹果白色玻璃）：
//  - 锁屏：LockScreenLyricsView（白玻璃卡：上句淡 / 当前句亮 / 下句淡 + 进度 + 刷新键）
//  - 灵动岛展开态：leading 封面+歌名 / trailing 时间 / bottom 三行歌词 + 三键播放控制
//  - 灵动岛紧凑态：compactLeading 当前句步进窗口 / compactTrailing 封面 / minimal 封面+进度环
//
//  灵动岛本体是系统黑底（Apple 不允许改色），因此岛内一律墨底白字；
//  白玻璃只出现在锁屏卡片与 App 内的浮动功能层。
//  所有时间由 TimelineView 按 anchorDate / anchorElapsed 本地推导，Widget 不发网络请求。
//

import ActivityKit
import WidgetKit
import SwiftUI

struct LyricsLiveActivity: Widget {

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            LockScreenLyricsView(state: context.state)
                .activityBackgroundTint(Color.white.opacity(0.20))
                .activitySystemActionForegroundColor(IslandColors.accent)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    IslandExpandedHeader(state: context.state)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandExpandedClock(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        IslandExpandedLyrics(state: context.state)
                        IslandExpandedControls(state: context.state)
                    }
                }
            } compactLeading: {
                IslandCompactLeading(state: context.state)
            } compactTrailing: {
                IslandCompactTrailing(state: context.state)
            } minimal: {
                IslandMinimal(state: context.state)
            }
            .widgetURL(URL(string: "musicisland://nowplaying"))
            .keylineTint(IslandColors.accent)
        }
    }
}