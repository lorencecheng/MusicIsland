//
//  LRCParser.swift
//  MusicIsland · 主 App
//
//  LRC 文本解析器：纯函数、无网络依赖、无 UI 依赖，便于后续补单元测试。
//  支持多行时间戳展开、[offset:] 全局偏移、字级 <mm:ss.xx> 标签剔除；
//  空行保留用于间奏留白，结果按时间升序排列。
//

import Foundation

enum LRCParser {

    private static let timeTagRegex = try? NSRegularExpression(
        pattern: #"\[(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?\]"#
    )
    private static let charTagRegex = try? NSRegularExpression(
        pattern: #"<\d{1,2}:\d{1,2}(?:\.\d{1,3})?>"#
    )
    private static let metaRegex = try? NSRegularExpression(
        pattern: #"^\[(ti|ar|al|offset):(.*)\]$"#
    )

    /// 解析一段 LRC 文本。输入为空或没有任何时间轴行时，返回纯文本兜底结果。
    static func parse(_ lrc: String) -> SyncedLyrics {
        var offset: TimeInterval = 0
        var title: String?
        var artist: String?
        var lines: [LyricLine] = []

        lrc.enumerateLines { rawLine, _ in
            let line = rawLine

            // 元信息行：整行就是 [ti:...] 这类标签，不含可演唱时间戳。
            if let meta = metaRegex?.firstMatch(
                in: line,
                range: NSRange(line.startIndex..., in: line)
            ) {
                let key = substring(meta, capture: 1, in: line)
                let value = substring(meta, capture: 2, in: line)
                switch key {
                case "ti": title = value
                case "ar": artist = value
                case "al": break
                case "offset": offset = parseOffset(value)
                default: break
                }
                return
            }

            guard let timeTags = timeTagRegex?.matches(
                in: line,
                range: NSRange(line.startIndex..., in: line)
            ), !timeTags.isEmpty else { return }

            // 先剥掉时间戳，再剔除字级标签；文本保留空串以承载间奏留白。
            var text = timeTagRegex?.stringByReplacingMatches(
                in: line,
                range: NSRange(line.startIndex..., in: line),
                withTemplate: ""
            ) ?? line
            text = charTagRegex?.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: ""
            ) ?? text
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

            for match in timeTags {
                guard let minutes = Int(substring(match, capture: 1, in: line)),
                      let seconds = Int(substring(match, capture: 2, in: line)) else {
                    continue
                }
                let fraction = fractionSeconds(substring(match, capture: 3, in: line))
                let time = TimeInterval(minutes * 60 + seconds) + fraction
                lines.append(LyricLine(time: time, text: trimmed))
            }
        }

        lines.sort { $0.time < $1.time }

        if lines.isEmpty {
            return SyncedLyrics(
                lines: [],
                offset: offset,
                isSynced: false,
                plainText: lrc.trimmingCharacters(in: .whitespacesAndNewlines),
                title: title,
                artist: artist
            )
        }

        return SyncedLyrics(
            lines: lines,
            offset: offset,
            isSynced: true,
            title: title,
            artist: artist
        )
    }

    // MARK: - 私有工具

    private static func substring(_ match: NSTextCheckingResult, capture: Int, in text: String) -> String {
        guard match.range(at: capture).location != NSNotFound,
              let range = Range(match.range(at: capture), in: text) else {
            return ""
        }
        return String(text[range])
    }

    /// LRC offset 单位是毫秒；本工程 offset 正值表示歌词提前，故直接折算为秒并保留符号。
    private static func parseOffset(_ text: String) -> TimeInterval {
        let cleaned = text.trimmingCharacters(in: .whitespaces)
        guard let milliseconds = Double(cleaned) else { return 0 }
        return milliseconds / 1000
    }

    /// 两位小数按百分之一秒，三位按千分之一秒，一位按十分之一秒；兼容各种 LRC 写法。
    private static func fractionSeconds(_ text: String) -> TimeInterval {
        guard let value = Double(text), !text.isEmpty else { return 0 }
        switch text.count {
        case 1: return value / 10
        case 2: return value / 100
        default: return value / 1000
        }
    }
}
