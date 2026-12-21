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

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 当前应展示的窗口行；无歌词或窗口为空时返回 nil。
    /// 落在间奏空行时：优先回退到窗口内最近一句非空歌词（保持上一句），窗口前部没有时才向后找下一句。
    /// 当前应展示的窗口行下标：落在间奏空行时先回退到窗口内最近一句非空歌词，窗口前部没有时才向后找。
    static func currentWindowIndex(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> Int? {
        guard let index = state.windowIndex(at: now),
              state.window.indices.contains(index) else {
            return nil
        }
        if !isBlank(state.window[index].text) { return index }
        var back = index - 1
        while back >= 0 {
            if !isBlank(state.window[back].text) { return back }
            back -= 1
        }
        var forward = index + 1
        while forward < state.window.count {
            if !isBlank(state.window[forward].text) { return forward }
            forward += 1
        }
        return nil
    }

    /// 当前应展示的窗口行；无歌词或窗口为空时返回 nil。
    static func current(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> WindowLine? {
        guard let index = currentWindowIndex(state: state, at: now),
              state.window.indices.contains(index) else {
            return nil
        }
        return state.window[index]
    }

    /// 上一行（当前行之前最近一句非空歌词）；不存在时返回 nil。
    static func previous(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> WindowLine? {
        guard let currentIndex = currentWindowIndex(state: state, at: now) else { return nil }
        var index = currentIndex - 1
        while index >= 0 {
            if !isBlank(state.window[index].text) { return state.window[index] }
            index -= 1
        }
        return nil
    }

    /// 下一行（当前行之后最近一句非空歌词）；不存在时返回 nil。
    static func next(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> WindowLine? {
        guard let index = state.windowIndex(at: now) else { return nil }
        var nextIndex = index + 1
        while state.window.indices.contains(nextIndex) {
            if !isBlank(state.window[nextIndex].text) { return state.window[nextIndex] }
            nextIndex += 1
        }
        return nil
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
            return "暂无歌词"
        }
        return current(state: state, at: now)?.text ?? "暂无歌词"
    }

    /// 下一行文本（次色小字）；不存在返回 nil。
    static func nextText(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> String? {
        guard state.hasSyncedLyrics else { return nil }
        return next(state: state, at: now)?.text
    }

    /// 上一行文本（淡句）；不存在返回 nil。
    static func previousText(
        state: LyricsActivityAttributes.ContentState,
        at now: Date
    ) -> String? {
        guard state.hasSyncedLyrics else { return nil }
        return previous(state: state, at: now)?.text
    }

    /// 紧凑态「步进窗口」：Live Activity 不支持连续跑马灯，改为在当前句内每 0.9 秒向右步进 1 个字，
    /// 由 TimelineView 每秒重新求值，无需 App 额外推送；离开 App 时冻结在当前窗口。
    static func compactSnippet(
        state: LyricsActivityAttributes.ContentState,
        at now: Date,
        maxChars: Int = 7
    ) -> String {
        let limit = max(1, maxChars)
        guard state.hasSyncedLyrics else { return limit <= 2 ? "无词" : "暂无歌词" }
        guard let line = current(state: state, at: now) else { return "♪" }
        // v1.7.2 真机缺陷修复：歌词行里的空格/全角空格只是断句停顿，旧实现把它当字符计入步进窗口，
        // 窗口滑到「空格 + 字」时整窗只剩 1 个可见字（build-212 灵动岛极简态只显示「孩」「路」）。
        // 先剔除全部空白字符再切窗，保证每一步都是满窗实字；窗口尺寸/步进节奏保持 0.9s/字不变。
        let text = String(line.text.filter { !$0.isWhitespace })
        guard !text.isEmpty else { return "♪" }
        let chars = Array(text)
        guard chars.count > limit else { return text }
        guard let index = currentWindowIndex(state: state, at: now) else {
            return String(chars.prefix(limit))
        }
        let start = state.lineStartDate(index: index)
        let step = max(0, Int(now.timeIntervalSince(start) / 0.9))
        let span = chars.count - limit + 1
        let offset = span > 0 ? step % span : 0
        return String(chars[offset..<(offset + limit)])
    }
}
