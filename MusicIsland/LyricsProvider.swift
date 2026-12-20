//
//  LyricsProvider.swift
//  MusicIsland · 主 App
//
//  歌词来源抽象层。当前唯一实现是 LRCLIBClient，抽出协议是为了将来接入
//  自有曲库或其他三方源时，不改动 Coordinator 与 UI 层。
//

import Foundation

/// 一次歌词匹配所需的曲目信息。字段与 TrackSnapshot 对齐，避免上层做转换。
public struct LyricsQuery: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval

    public init(title: String, artist: String, album: String, duration: TimeInterval) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }
}

/// 歌词获取失败的分类。文案面向用户，区分「网络问题」与「曲库未收录」。
public enum LyricsError: Error, Equatable, Sendable {
    /// 曲库中没有匹配曲目（含时长不通过校验）
    case notFound
    /// 传输层错误，携带可读原因
    case network(String)
    /// 返回体无法解析
    case invalidResponse
}

extension LyricsError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notFound:
            return "未匹配到逐行歌词（LRCLIB / 网易云音乐均未收录）"
        case .network(let message):
            return "网络请求失败：\(message)"
        case .invalidResponse:
            return "歌词数据格式异常，请稍后重试"
        }
    }
}

/// 歌词提供者。实现必须是 Sendable：网络工作在主 actor 之外完成。
public protocol LyricsProvider: Sendable {
    /// 按查询获取歌词。命中本地缓存时应直接返回，不再打网络。
    func fetch(query: LyricsQuery) async throws -> SyncedLyrics
}
