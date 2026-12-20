//
//  LiveActivityController.swift
//  MusicIsland · 主 App
//
//  Live Activity 生命周期封装：请求、更新、结束、全量清理。
//  推送节奏与节流由 LyricsCoordinator 决策，本类只保证 Activity API 调用正确，
//  并在系统未授权活动时静默降级，不抛致命错误。
//

import ActivityKit
import Foundation

@MainActor
final class LiveActivityController {

    /// 当前正在进行的活动；切歌时由 Coordinator 决定 end 旧的再 start 新的。
    private var current: Activity<LyricsActivityAttributes>?

    /// 系统是否允许 Live Activity（含「设置 → 灵动岛」总开关）。
    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    init() {
        // 冷启动时恢复对残留活动的引用，避免重复请求或无法收尾。
        current = Activity<LyricsActivityAttributes>.activities.first
    }

    /// 请求一条新的 Live Activity。pushType 传 nil：本工程只走 App 本地更新，不接推送。
    func start(trackKey: String, state: LyricsActivityAttributes.ContentState) async {
        guard areActivitiesEnabled else { return }

        let attributes = LyricsActivityAttributes(trackKey: trackKey)
        let content = makeContent(state: state)

        do {
            let activity = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
            current = activity
        } catch {
            // 请求失败多为系统限额或授权变化，留待下一次 tick 重试，不打断 UI。
        }
    }

    /// 更新当前活动的内容与过期时间。
    func update(state: LyricsActivityAttributes.ContentState) async {
        guard let activity = current else { return }
        let content = makeContent(state: state)
        await activity.update(content)
    }

    /// 结束当前活动；dismissalPolicy 用 immediate，关闭后不在锁屏残留。
    func end() async {
        guard let activity = current else { return }
        await activity.end(nil, dismissalPolicy: .immediate)
        current = nil
    }

    /// 结束系统中所有本 App 的活动，用于登出/异常恢复等兜底场景。
    func endAll() async {
        for activity in Activity<LyricsActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        current = nil
    }

    // MARK: - 私有

    private func makeContent(state: LyricsActivityAttributes.ContentState) -> ActivityContent<LyricsActivityAttributes.ContentState> {
        // v1.7：与 Apple Music 自己的实时活动并存时，用最高 relevance 争取灵动岛主展示位；
        // 每次行切换/心跳 update 都会刷新该分值，避免只露出 Apple Music 的「左封面右波形」。
        let now = Date()
        let remaining = state.isPlaying ? max(0, state.duration - state.elapsed(at: now)) : 0
        let songEnd = now.addingTimeInterval(remaining + 2 * 60)
        let staleDate = max(now.addingTimeInterval(15 * 60), songEnd)
        return ActivityContent(state: state, staleDate: staleDate, relevanceScore: 100.0)
    }
}
