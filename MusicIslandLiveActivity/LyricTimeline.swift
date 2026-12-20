//
//  LyricTimeline.swift
//  MusicIsland · Live Activity Widget Extension
//
//  纯函数时间轴推导：Widget 与主 App 预览共用同一套算法，
//  保证「当前行 / 下一行 / 进度」两边算出来一致。
//  Widget 不发网络请求、不读用户设置，只依据 ContentState 的
//  anchorDate / anchorElapsed 自行推导。
//

import ActivityKit
import Foundation

enum LyricTimeline {

    /// 当前应展示的窗口行；无歌词或窗口为空时返回 nil。
    static func current(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> WindowLine? {
        guard let index = state.windowIndex(at: now),
              state.window.indices.contains(index) else {
            return nil
        }
        return state.window[index]
    }

    /// 下一行（当前行的后继）；不存在时返回 nil。
    static func next(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> WindowLine? {
        guard let index = state.windowIndex(at: now) else { return nil }
        let nextIndex = index + 1
        guard state.window.indices.contains(nextIndex) else { return nil }
        return state.window[nextIndex]
    }

    /// 当前行在整首歌词中的窗口下标（0 起）；无歌词返回 nil。
    static func currentIndex(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> Int? {
        state.windowIndex(at: now)
    }

    /// 播放进度 0...1。
    static func progress(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> Double {
        state.progress(at: now)
    }

    /// 已播放秒数。
    static func elapsed(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> TimeInterval {
        state.elapsed(at: now)
    }

    /// 当前行的起始时刻：MarqueeText 从该时刻起计时，换行后位移归零重滚。
    static func lineStartDate(
        state: LyricsActivityAttributes.ContentState,
        index: Int
    ) -> Date {
        state.lineStartDate(index: index)
    }

    /// 当前行文本；未匹配到逐行歌词时退回占位文案。
    static func currentText(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> String {
        guard state.hasSyncedLyrics else {
            return SyncedLyrics.placeholder.plainText ?? "暂无歌词"
        }
        return current(state: state, at: now)?.text ?? ""
    }

    /// 下一行文本（次色小字）；不存在返回 nil。
    static func nextText(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> String? {
        guard state.hasSyncedLyrics else { return nil }
        return next(state: state, at: now)?.text
    }
}
