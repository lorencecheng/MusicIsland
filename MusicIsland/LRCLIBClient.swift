//
//  LRCLIBClient.swift
//  MusicIsland · 主 App
//
//  LRCLIB 第三方曲库客户端：负责「网络请求 + 磁盘缓存 + 候选挑选」，
//  LRC 文本解析交给 LRCParser，错误分类遵循 LyricsProvider 协议。
//
//  缓存策略：Caches/Lyrics/<sha256>.json，同一查询 10 分钟内不重复打网络；
//  手动粘贴的歌词也写入同一槽位，重新匹配前由 Coordinator 主动剔除缓存。
//

import Foundation
import CryptoKit

final class LRCLIBClient: LyricsProvider, Sendable {

    static let shared = LRCLIBClient()

    /// 缓存有效期：10 分钟。短于这个值，切回同一首歌不会重复请求；
    /// 长于这个值，曲库更新后用户也要等较久才能拿到新歌词。
    private let cacheValidity: TimeInterval = 600

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        configuration.httpAdditionalHeaders = [
            "User-Agent": "MusicIsland/1.0 (iOS Live Activity lyrics; contact: com.lorence.musicisland)"
        ]
        return URLSession(configuration: configuration)
    }()

    private let cacheDirectory: URL?

    private struct CacheEntry: Codable {
        let fetchedAt: Date
        let lyrics: SyncedLyrics
    }

    /// LRCLIB 返回体字段；与网络相关的字段全部可选，兜底走纯文本或未匹配。
    private struct LRCEntry: Decodable {
        let id: Int?
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: TimeInterval?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private init() {
        let base = try? FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        cacheDirectory = base?.appendingPathComponent("Lyrics", isDirectory: true)
    }

    // MARK: - LyricsProvider

    func fetch(query: LyricsQuery) async throws -> SyncedLyrics {
        let key = cacheKey(for: query)
        if let cached = readCached(key: key),
           Date().timeIntervalSince(cached.fetchedAt) < cacheValidity {
            return cached.lyrics
        }

        let lyrics = try await fetchRemote(query: query)
        writeCached(key: key, lyrics: lyrics)
        return lyrics
    }

    // MARK: - 缓存维护（供设置页调用）

    /// 写入手动歌词覆盖当前槽位。
    func saveManual(lyrics: SyncedLyrics, query: LyricsQuery) {
        writeCached(key: cacheKey(for: query), lyrics: lyrics)
    }

    /// 剔除单个查询的缓存，用于「重新匹配」强制走网络。
    func removeCached(query: LyricsQuery) {
        guard let url = cachedFileURL(key: cacheKey(for: query)) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// 清空全部歌词缓存。
    func clearCache() {
        guard let folder = cacheDirectory else { return }
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// 当前缓存的歌曲条数。
    func cachedSongCount() -> Int {
        guard let folder = cacheDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else {
            return 0
        }
        return files.filter { $0.pathExtension == "json" }.count
    }

    // MARK: - 远端请求

    private func fetchRemote(query: LyricsQuery) async throws -> SyncedLyrics {
        // 先走精确接口 /api/get；唯一一次退避重试由底层 data(for:) 负责，
        // 这里不再重发 /api/get。404、本地时长校验不通过或传输层错误，统一降级搜索。
        do {
            if let entry = try await requestGet(query: query) {
                return assemble(entry: entry, query: query)
            }
        } catch {
            // 落到搜索接口按候选规则挑选。
        }
        return try await requestSearch(query: query)
    }

    private func requestGet(query: LyricsQuery) async throws -> LRCEntry? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        components?.queryItems = [
            URLQueryItem(name: "track_name", value: query.title),
            URLQueryItem(name: "artist_name", value: query.artist),
            URLQueryItem(name: "album_name", value: query.album),
            URLQueryItem(name: "duration", value: String(Int(query.duration.rounded())))
        ]
        guard let url = components?.url else { throw LyricsError.invalidResponse }
        let data = try await data(for: url)
        let entry = try JSONDecoder().decode(LRCEntry.self, from: data)

        // 本地补一道 ±2s 校验：服务端时长缺失或偏差超阈值视为未命中，交由搜索接口挑选。
        if let duration = entry.duration, query.duration > 0,
           abs(duration - query.duration) > 2 {
            throw LyricsError.notFound
        }
        return entry
    }

    private func requestSearch(query: LyricsQuery) async throws -> SyncedLyrics {
        var components = URLComponents(string: "https://lrclib.net/api/search")
        components?.queryItems = [
            URLQueryItem(name: "track_name", value: query.title),
            URLQueryItem(name: "artist_name", value: query.artist)
        ]
        guard let url = components?.url else { throw LyricsError.invalidResponse }
        let data = try await data(for: url)
        let entries = try JSONDecoder().decode([LRCEntry].self, from: data)

        // 规则 1：必须有逐行歌词。
        let synced = entries.filter { $0.syncedLyrics != nil && !($0.syncedLyrics?.isEmpty ?? true) }
        guard !synced.isEmpty else { throw LyricsError.notFound }

        // 规则 2：标题归一化后相等者优先；再优先歌手也对得上的候选（避免同名翻唱 / 合辑版）。
        // 归一化后标题全都对不上时，才退回全部候选按时长挑。
        let normalizedTitle = TrackSnapshot.normalize(query.title)
        let normalizedArtist = TrackSnapshot.normalize(query.artist)
        let titled = synced.filter { TrackSnapshot.normalize($0.trackName ?? "") == normalizedTitle }
        let artistMatched = titled.filter { entry in
            guard !normalizedArtist.isEmpty else { return false }
            let a = TrackSnapshot.normalize(entry.artistName ?? "")
            return a == normalizedArtist || a.contains(normalizedArtist) || normalizedArtist.contains(a)
        }
        let pool = !artistMatched.isEmpty ? artistMatched : (titled.isEmpty ? synced : titled)

        // 规则 3：时长差 ≤3s，多条时取差值最小者；逐候选做时间轴合理性校验，
        // 宁可判未匹配也不拿错位的时间轴去配歌。
        let scored = pool.compactMap { entry -> (LRCEntry, Double)? in
            guard let duration = entry.duration else { return nil }
            return (entry, abs(duration - query.duration))
        }.sorted { $0.1 < $1.1 }

        guard scored.first.map({ $0.1 <= 3 }) == true else {
            throw LyricsError.notFound
        }
        for (entry, diff) in scored where diff <= 3 {
            if let valid = syncedCandidate(from: entry, query: query) {
                return valid
            }
        }
        throw LyricsError.notFound
    }

    /// 时间轴合理性校验（v1.4）：
    /// - 至少 3 行、按时间升序、末行晚于首行；
    /// - 已知时长时：首行不晚于时长的 85%，末行不超出时长 3 秒。
    /// 明显越界说明是别的版本 / 别的时长的时间轴，直接判无效。
    private func syncedCandidate(from entry: LRCEntry, query: LyricsQuery) -> SyncedLyrics? {
        guard entry.instrumental != true,
              let raw = entry.syncedLyrics, !raw.isEmpty else { return nil }
        let parsed = LRCParser.parse(raw)
        guard parsed.isSynced, parsed.lines.count >= 3 else { return nil }
        guard let first = parsed.lines.first?.time, let last = parsed.lines.last?.time, last > first else { return nil }
        if query.duration > 0 {
            guard first >= 0, first <= query.duration * 0.85, last <= query.duration + 3 else { return nil }
        }
        var lyrics = parsed
        lyrics.source = .lrclib
        lyrics.title = entry.trackName ?? query.title
        lyrics.artist = entry.artistName ?? query.artist
        return lyrics
    }

    /// 带 8s 超时与一次退避重试的底层请求；404 不重试，直接抛 notFound。
    private func data(for url: URL) async throws -> Data {
        var transportError: Error?
        for attempt in 0...1 {
            do {
                let (data, response) = try await session.data(from: url)
                if let http = response as? HTTPURLResponse {
                    if http.statusCode == 404 { throw LyricsError.notFound }
                    guard (200...299).contains(http.statusCode) else {
                        throw LyricsError.network("HTTP \(http.statusCode)")
                    }
                }
                return data
            } catch let error as LyricsError {
                if error == .notFound { throw error }
                transportError = error
            } catch {
                transportError = error
            }
            if attempt == 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        throw LyricsError.network(transportError?.localizedDescription ?? "未知网络错误")
    }

    // MARK: - 结果组装

    private func assemble(entry: LRCEntry, query: LyricsQuery) -> SyncedLyrics {
        let title = entry.trackName ?? query.title
        let artist = entry.artistName ?? query.artist

        // 纯音乐曲目：曲库标记 instrumental，不参与逐行展示。
        if entry.instrumental == true {
            return SyncedLyrics(
                lines: [],
                isSynced: false,
                plainText: "纯音乐 · 无歌词",
                source: .lrclib,
                title: title,
                artist: artist
            )
        }

        if let synced = entry.syncedLyrics, !synced.isEmpty {
            if let validated = syncedCandidate(from: entry, query: query) {
                return validated
            }
            // 时间轴与歌曲时长明显不符：退到纯文本（可读但不跟随），不显示错位歌词。
            if let plain = entry.plainLyrics, !plain.isEmpty {
                return SyncedLyrics(
                    lines: [],
                    isSynced: false,
                    plainText: plain,
                    source: .lrclib,
                    title: title,
                    artist: artist
                )
            }
            return SyncedLyrics(
                lines: [],
                isSynced: false,
                plainText: "未匹配到时间轴可靠的歌词",
                source: .lrclib,
                title: title,
                artist: artist
            )
        }

        if let plain = entry.plainLyrics, !plain.isEmpty {
            return SyncedLyrics(
                lines: [],
                isSynced: false,
                plainText: plain,
                source: .lrclib,
                title: title,
                artist: artist
            )
        }

        return SyncedLyrics(
            lines: [],
            isSynced: false,
            plainText: "未匹配到歌词",
            source: .placeholder
        )
    }

    // MARK: - 缓存读写

    private func cacheKey(for query: LyricsQuery) -> String {
        let raw = "\(TrackSnapshot.normalize(query.title))|\(TrackSnapshot.normalize(query.artist))|\(Int(query.duration.rounded()))"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func cachedFileURL(key: String) -> URL? {
        cacheDirectory?.appendingPathComponent(key).appendingPathExtension("json")
    }

    private func readCached(key: String) -> CacheEntry? {
        guard let url = cachedFileURL(key: key),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CacheEntry.self, from: data)
    }

    private func writeCached(key: String, lyrics: SyncedLyrics) {
        guard let folder = cacheDirectory else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let url = cachedFileURL(key: key) else { return }
        let entry = CacheEntry(fetchedAt: Date(), lyrics: lyrics)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
