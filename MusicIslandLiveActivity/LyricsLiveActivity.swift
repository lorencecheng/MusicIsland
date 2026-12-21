//
//  LyricsLiveActivity.swift
//  MusicIsland · Live Activity Widget Extension
//
//  ActivityConfiguration 组装（v1.4 · 苹果白色玻璃）：
//  - 锁屏：LockScreenLyricsView（白玻璃卡：上句淡 / 当前句亮 / 下句淡 + 进度 + 刷新键）—— 直接渲染，不包 TimelineView
//  - 灵动岛展开态：leading 封面+歌名 / trailing 时间 / bottom 三行歌词 + 三键播放控制
//  - 灵动岛紧凑态：compactLeading 当前句步进窗口 / compactTrailing 封面 / minimal 封面+进度环
//
//  灵动岛本体是系统黑底（Apple 不允许改色），因此岛内一律墨底白字；
//  白玻璃只出现在锁屏卡片与 App 内的浮动功能层。
//  灵动岛内仍由 TimelineView 本地步进（真机确认灵动岛会执行；只有锁屏不执行）。
//

import ActivityKit
import WidgetKit
import SwiftUI

struct LyricsLiveActivity: Widget {

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            // v1.7.2 P0（build-212 真机空白卡根因）：锁屏/黑屏下 Live Activity **不会执行 TimelineView**，
            // 其闭包里的整张卡（三行歌词 + 进度 + 时间）都不会被求值，只剩系统 activityBackgroundTint 毛玻璃 → 空白。
            // 因此锁屏卡直接同步渲染（Date() 取求值时刻）；歌词行由 App 逐句切换时立即推送 + 播放中 2.5s 心跳补推，
            // 进度/时间仍由系统 Text(timerInterval:) / ProgressView(timerInterval:) 自走。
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
                // 受限宽度自适应仅在 iOS 27 SDK 构建（定义 MUSICISLAND_IOS27_SDK）时启用；
                // 默认固定 3 字/44pt 紧凑窗，保证 iOS 26 SDK 可编译、左句正常显示。
                #if MUSICISLAND_IOS27_SDK
                if #available(iOS 27.0, *) {
                    IslandAdaptiveLeading(state: context.state)
                } else {
                    IslandCompactLeading(state: context.state)
                }
                #else
                IslandCompactLeading(state: context.state)
                #endif
            } compactTrailing: {
                #if MUSICISLAND_IOS27_SDK
                if #available(iOS 27.0, *) {
                    IslandAdaptiveTrailing(state: context.state)
                } else {
                    IslandCompactTrailing(state: context.state)
                }
                #else
                IslandCompactTrailing(state: context.state)
                #endif
            } minimal: {
                IslandMinimal(state: context.state)
            }
            .widgetURL(URL(string: "musicisland://nowplaying"))
            .keylineTint(IslandColors.accent)
        }
    }
}