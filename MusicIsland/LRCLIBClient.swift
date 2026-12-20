//
//  LRCLIBClient.swift
//  MusicIsland · 主 App
//
//  歌词客户端：负责「网络请求 + 磁盘缓存 + 候选挑选」。
//  · 主源：LRCLIB（/api/get 精确接口 → /api/search 多查询变体 + 统一打分）
//  · 兜底：网易云音乐公开歌词接口（LRCLIB 未收录时）
//  LRC 文本解析交给 LRCParser，错误分类遵循 LyricsProvider 协议。
//
//  v1.6 修复「很多歌没有歌词」：
//    1) Apple Music 在港台区返回繁体歌名 / 歌手（張敬軒、陳奕迅、演員），LRCLIB 条目多为简体
//       或相反，旧逻辑用原字符串查 track_name/artist_name 直接 0 结果 → 现在查询与比较都做繁简折叠；
//    2) 去掉 (Live) / (Remastered) 等括号后缀、主歌手拆分后再查，并支持 title-only 与 q 模糊查询；
//    3) 时长容差从 ±3s 分档放宽到 ±15s（标题/歌手越匹配越宽松），并处理 LRCLIB 时长为 0 的条目；
//    4) 统一打分选最优候选，而不是只认可严格相等的那一条；
//    5) LRCLIB 真没有（或只有现场版时长差太远）时，自动降级网易云音乐，并过滤开头的作词/作曲等制作信息行。
//
//  缓存策略：Caches/Lyrics/<sha256>.json，同一查询 10 分钟内不重复打网络；
//  手动粘贴的歌词也写入同一槽位，重新匹配前由 Coordinator 主动剔除缓存。
//

import Foundation
import CryptoKit

/// 「搜索歌词」结果条目：来源、曲目信息、首句预览与可直接绑定的歌词。
struct LyricsSearchResult: Identifiable, Hashable, Sendable {
    let id: String
    let source: String
    let title: String
    let artist: String
    let duration: TimeInterval
    let preview: String
    let lyrics: SyncedLyrics
    let score: Double
}

final class LRCLIBClient: LyricsProvider, Sendable {

    static let shared = LRCLIBClient()

    /// 缓存有效期：10 分钟。
    private let cacheValidity: TimeInterval = 600

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        configuration.httpAdditionalHeaders = [
            "User-Agent": "MusicIsland/1.6 (iOS Live Activity lyrics; contact: com.lorence.musicisland)"
        ]
        return URLSession(configuration: configuration)
    }()

    private let neteaseSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15",
            "Referer": "https://music.163.com/"
        ]
        return URLSession(configuration: configuration)
    }()

    private let thirdPartySession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 8
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        ]
        return URLSession(configuration: configuration)
    }()

    private let cacheDirectory: URL?
    /// 用户手动搜索绑定 / 粘贴的歌词（按歌曲身份持久化，自动匹配永不覆盖）。
    private let bindingDirectory: URL?

    private struct CacheEntry: Codable {
        let fetchedAt: Date
        let lyrics: SyncedLyrics
    }

    /// LRCLIB 返回体字段；与网络相关的字段全部可选。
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

    private struct SearchVariant {
        let title: String
        let artist: String
        let fuzzy: Bool
    }

    private struct MatchScore {
        let total: Double
    }

    // MARK: 网易云返回体

    private struct NESearchResponse: Decodable {
        let result: NEResult?
    }

    private struct NEResult: Decodable {
        let songs: [NESong]?
    }

    private struct NESong: Decodable {
        let id: Int
        let name: String?
        let artists: [NEArtist]?
        /// 毫秒
        let duration: TimeInterval?
    }

    private struct NEArtist: Decodable {
        let name: String?
    }

    private struct NELyricResponse: Decodable {
        let lrc: NELrc?
        let tlyric: NELrc?
        let nolyric: Bool?
        let uncollected: Bool?
    }

    private struct NELrc: Decodable {
        let lyric: String?
    }

    private static let creditRegex = try? NSRegularExpression(
        pattern: #"^\s*(作词|作詞|作曲|编曲|編曲|词|詞|曲|制作人|製作人|监制|監製|混音|母带|母帶|录音|錄音|吉他|贝斯|貝斯|和声|和聲|出品|发行|發行|Produced by|Mixed by|Mastered by|Written by|Lyrics by|Composed by|Arranged by)\s*[:：]"#,
        options: [.caseInsensitive]
    )

    private init() {
        let base = try? FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        cacheDirectory = base?.appendingPathComponent("Lyrics", isDirectory: true)
        let support = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        bindingDirectory = support?.appendingPathComponent("ManualLyrics", isDirectory: true)
    }

    // MARK: - LyricsProvider

    func fetch(query: LyricsQuery) async throws -> SyncedLyrics {
        // 用户手动绑定 / 粘贴的歌词优先，自动匹配永不覆盖。
        if let bound = readBinding(query: query) { return bound }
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

    // MARK: - 远端请求总入口

    private func fetchRemote(query: LyricsQuery) async throws -> SyncedLyrics {
        // 1) 精确接口 /api/get：原版 + 清洗/繁简变体。命中即返回。
        var networkError: Error?
        for variant in exactGetVariants(for: query) {
            do {
                if let entry = try await requestGet(
                    query: query,
                    title: variant.title,
                    artist: variant.artist,
                    useAlbum: variant.useAlbum
                ) {
                    let assembled = assemble(entry: entry, query: query)
                    if assembled.isSynced { return assembled }
                }
            } catch let error as LyricsError {
                if case .network = error { networkError = error }
            } catch {
                networkError = error
            }
        }

        // 2) 搜索接口：多查询变体 + 统一打分。
        let result = await searchLRCLIB(query: query)
        if let lyrics = result.lyrics { return lyrics }
        if let error = result.error { networkError = error }

        // 3) 网易云音乐兜底（带 tlyric 译文）。
        if let lyrics = await searchNetEase(query: query) { return lyrics }
        // 4) QQ 音乐兜底。
        if let lyrics = await searchQQ(query: query) { return lyrics }
        // 5) 酷狗兜底（KRC 加密跳过，仅取 LRC）。
        if let lyrics = await searchKugou(query: query) { return lyrics }

        if let networkError { throw networkError }
        throw LyricsError.notFound
    }

    // MARK: - LRCLIB 精确接口

    private func requestGet(
        query: LyricsQuery,
        title: String,
        artist: String,
        useAlbum: Bool
    ) async throws -> LRCEntry? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        var items = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        if useAlbum && !query.album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: query.album))
        }
        items.append(URLQueryItem(name: "duration", value: String(Int(query.duration.rounded()))))
        components?.queryItems = items
        guard let url = components?.url else { throw LyricsError.invalidResponse }
        let data = try await data(for: url)
        let entry = try JSONDecoder().decode(LRCEntry.self, from: data)

        // 本地补一道 ±2s 校验：服务端时长缺失或偏差超阈值视为未命中，交由搜索接口挑选。
        if let duration = entry.duration, duration > 0, query.duration > 0,
           abs(duration - query.duration) > 2 {
            throw LyricsError.notFound
        }
        return entry
    }

    // MARK: - LRCLIB 搜索（多查询变体 + 统一打分）

    private func searchLRCLIB(query: LyricsQuery) async -> (lyrics: SyncedLyrics?, error: Error?) {
        var best: (score: Double, lyrics: SyncedLyrics)?
        var lastError: Error?
        var seen = Set<String>()

        for variant in searchVariants(for: query) {
            let entries: [LRCEntry]
            do {
                entries = try await searchEntries(title: variant.title, artist: variant.artist, fuzzy: variant.fuzzy)
            } catch {
                lastError = error
                continue
            }
            for entry in entries {
                let key = entry.id.map(String.init)
                    ?? "\(entry.trackName ?? "")|\(entry.artistName ?? "")|\(entry.duration ?? 0)"
                if seen.contains(key) { continue }
                seen.insert(key)
                if let scored = score(entry: entry, query: query) {
                    if best == nil || scored.score > (best?.score ?? 0) {
                        best = (scored.score, scored.lyrics)
                    }
                }
            }
            // 已拿到高置信候选（标题一致 + 歌手匹配 + 时长差 ≤3s 或接近）就不再发更多请求。
            if let best, best.score >= 6.5 { break }
        }
        return (best?.lyrics, lastError)
    }

    private func searchEntries(title: String, artist: String, fuzzy: Bool) async throws -> [LRCEntry] {
        var components = URLComponents(string: "https://lrclib.net/api/search")
        if fuzzy {
            let q = artist.isEmpty ? title : "\(title) \(artist)"
            components?.queryItems = [URLQueryItem(name: "q", value: q)]
        } else if artist.isEmpty {
            components?.queryItems = [URLQueryItem(name: "track_name", value: title)]
        } else {
            components?.queryItems = [
                URLQueryItem(name: "track_name", value: title),
                URLQueryItem(name: "artist_name", value: artist)
            ]
        }
        guard let url = components?.url else { throw LyricsError.invalidResponse }
        let data = try await data(for: url)
        return (try? JSONDecoder().decode([LRCEntry].self, from: data)) ?? []
    }

    /// 给候选打分并验证时间轴；不合格返回 nil。
    private func score(entry: LRCEntry, query: LyricsQuery) -> (score: Double, lyrics: SyncedLyrics)? {
        guard entry.instrumental != true,
              let raw = entry.syncedLyrics, !raw.isEmpty else { return nil }
        guard let m = scoreMatch(
            trackName: entry.trackName ?? "",
            artistName: entry.artistName ?? "",
            duration: entry.duration,
            query: query
        ) else { return nil }
        guard let lyrics = validated(raw: raw, entryDuration: entry.duration, trackName: entry.trackName, artistName: entry.artistName, query: query) else {
            return nil
        }
        return (m.total, lyrics)
    }

    private func scoreMatch(
        trackName: String,
        artistName: String,
        duration: TimeInterval?,
        query: LyricsQuery
    ) -> MatchScore? {
        let nt = fold(query.title)
        let et = fold(trackName)
        guard !nt.isEmpty, !et.isEmpty else { return nil }

        let titleScore: Double
        if et == nt {
            titleScore = 1.0
        } else if et.contains(nt) || nt.contains(et) {
            titleScore = 0.85
        } else {
            return nil
        }

        let na = fold(query.artist)
        let ea = fold(artistName)
        let artistScore: Double
        if na.isEmpty || ea.isEmpty {
            artistScore = 0.75
        } else if ea == na || ea.contains(na) || na.contains(ea) {
            artistScore = 1.0
        } else {
            artistScore = 0.3
        }

        let d = duration ?? 0
        let durScore: Double
        if d <= 0 || query.duration <= 0 {
            durScore = 0.45
        } else {
            let diff = abs(d - query.duration)
            if diff <= 3 {
                durScore = 1.0
            } else if diff <= 6 {
                durScore = 0.72
            } else if diff <= 10 {
                durScore = 0.45
            } else if diff <= 15 {
                durScore = 0.2
            } else {
                return nil
            }
        }

        // 防误配：
        // · 歌手对不上（如 王菲 vs Faye Wong 这类别名）时，必须标题完全一致，且时长差 ≤3s；
        // · 标题只是包含关系时，若歌手也对不上，同样要求时长差 ≤3s。
        if artistScore < 0.9 {
            guard titleScore >= 1.0 else { return nil }
            if d > 0 && query.duration > 0 && abs(d - query.duration) > 3 { return nil }
        }
        if titleScore < 1.0 && artistScore < 0.9 && d > 0 && query.duration > 0 && abs(d - query.duration) > 3 {
            return nil
        }

        let total = titleScore * 3 + artistScore * 2 + durScore * 2
        return MatchScore(total: total)
    }

    /// 时间轴合理性校验：至少 3 行、按时间升序、首行不晚于时长 85%、末行不超出时长 3 秒。
    private func validated(
        raw: String,
        entryDuration: TimeInterval?,
        trackName: String?,
        artistName: String?,
        query: LyricsQuery,
        source: SyncedLyrics.Source = .lrclib,
        dropCredits: Bool = false
    ) -> SyncedLyrics? {
        let rawParsed = LRCParser.parse(raw)
        let parsed = dropCredits ? self.filterCredits(rawParsed) : rawParsed
        guard parsed.isSynced, parsed.lines.count >= 3 else { return nil }
        guard let first = parsed.lines.first?.time, let last = parsed.lines.last?.time, last > first else { return nil }
        let entryDurationValue = entryDuration ?? 0
        let checkDuration = entryDurationValue > 0 ? entryDurationValue : query.duration
        if checkDuration > 0 {
            guard first >= 0, first <= checkDuration * 0.85, last <= checkDuration + 3 else { return nil }
        }
        var lyrics = parsed
        lyrics.source = source
        lyrics.title = trackName ?? query.title
        lyrics.artist = artistName ?? query.artist
        return lyrics
    }

    /// 时间轴合理性校验（/api/get 结果组装用）。
    private func syncedCandidate(from entry: LRCEntry, query: LyricsQuery) -> SyncedLyrics? {
        guard entry.instrumental != true,
              let raw = entry.syncedLyrics, !raw.isEmpty else { return nil }
        return validated(
            raw: raw,
            entryDuration: entry.duration,
            trackName: entry.trackName,
            artistName: entry.artistName,
            query: query
        )
    }

    // MARK: - 网易云音乐兜底

    private func searchNetEase(query: LyricsQuery) async -> SyncedLyrics? {
        var candidates: [(song: NESong, score: Double)] = []
        var seen = Set<Int>()

        for keyword in neteaseKeywords(for: query).prefix(2) {
            guard let url = neteaseSearchURL(keyword: keyword),
                  let data = try? await neteaseData(for: url),
                  let response = try? JSONDecoder().decode(NESearchResponse.self, from: data),
                  let songs = response.result?.songs else { continue }
            for song in songs where !seen.contains(song.id) {
                seen.insert(song.id)
                let artists = (song.artists ?? []).compactMap { $0.name }.joined(separator: "/")
                let duration = (song.duration ?? 0) / 1000.0
                if let m = scoreMatch(trackName: song.name ?? "", artistName: artists, duration: duration, query: query) {
                    candidates.append((song, m.total))
                }
            }
            if candidates.contains(where: { $0.score >= 6.5 }) { break }
        }

        for candidate in candidates.sorted(by: { $0.score > $1.score }).prefix(4) {
            if let lyrics = await neteaseLyrics(song: candidate.song, query: query) { return lyrics }
        }
        return nil
    }

    /// 取单首网易云歌词（含 tlyric 译文映射）；无歌词 / 纯音乐 / 时间轴不合格返回 nil。
    private func neteaseLyrics(song: NESong, query: LyricsQuery) async -> SyncedLyrics? {
        guard let url = URL(string: "https://music.163.com/api/song/lyric?id=\(song.id)&lv=-1&kv=-1&tv=-1"),
              let data = try? await neteaseData(for: url),
              let response = try? JSONDecoder().decode(NELyricResponse.self, from: data),
              response.nolyric != true,
              response.uncollected != true,
              let raw = response.lrc?.lyric, !raw.isEmpty else { return nil }
        let artist = (song.artists ?? []).compactMap { $0.name }.joined(separator: "/")
        let duration = (song.duration ?? 0) / 1000.0
        guard var lyrics = validated(
            raw: raw,
            entryDuration: duration,
            trackName: song.name,
            artistName: artist,
            query: query,
            source: .netease,
            dropCredits: true
        ) else { return nil }
        lyrics.translations = translationMap(tlyric: response.tlyric?.lyric, originalLines: lyrics.lines)
        return lyrics
    }

    /// 把网易云 tlyric（同时间轴译文）映射成「原文行 → 译文行」。
    private func translationMap(tlyric: String?, originalLines: [LyricLine]) -> [String: String]? {
        guard let tlyric, !tlyric.isEmpty else { return nil }
        let parsed = LRCParser.parse(tlyric)
        guard !parsed.lines.isEmpty else { return nil }
        var map: [String: String] = [:]
        for line in originalLines {
            let key = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            if let match = parsed.lines.first(where: { abs($0.time - line.time) <= 0.4 }) {
                let text = match.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty, text != key {
                    map[key] = text
                }
            }
        }
        return map.isEmpty ? nil : map
    }

    private func neteaseSearchURL(keyword: String) -> URL? {
        var components = URLComponents(string: "https://music.163.com/api/search/get/web")
        components?.queryItems = [
            URLQueryItem(name: "s", value: keyword),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "offset", value: "0")
        ]
        return components?.url
    }

    private func neteaseData(for url: URL) async throws -> Data {
        let (data, response) = try await neteaseSession.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw LyricsError.network("NetEase HTTP \(http.statusCode)")
        }
        return data
    }

    private func neteaseKeywords(for query: LyricsQuery) -> [String] {
        let sTitle = simplified(cleanTitle(query.title))
        let sArtist = simplified(cleanArtist(query.artist))
        var out: [String] = []
        let combined = [sTitle, sArtist].filter { !$0.isEmpty }.joined(separator: " ")
        for keyword in [combined, sTitle] where !keyword.isEmpty {
            if !out.contains(keyword) { out.append(keyword) }
        }
        return out
    }

    /// 网易云歌词开头常带「[00:00.00] 作词 : 林夕」之类的制作信息行，展示前剔除。
    private func filterCredits(_ lyrics: SyncedLyrics) -> SyncedLyrics {
        guard let regex = Self.creditRegex, lyrics.lines.count > 3 else { return lyrics }
        let kept = lyrics.lines.filter { line in
            let text = line.text
            guard !text.isEmpty else { return true }
            let range = NSRange(text.startIndex..., in: text)
            return regex.firstMatch(in: text, range: range) == nil
        }
        guard kept.count >= 3 else { return lyrics }
        var out = lyrics
        out.lines = kept
        return out
    }

    // MARK: - 手动搜索候选（多源聚合）

    /// 「搜索歌词」：多源聚合候选，返回带来源 / 时长 / 首句预览的结果，供用户点选绑定。
    func searchCandidates(title: String, artist: String, duration: TimeInterval) async -> [LyricsSearchResult] {
        let query = LyricsQuery(title: title, artist: artist, album: "", duration: duration)
        var results: [LyricsSearchResult] = []
        results.append(contentsOf: await lrclibCandidates(query: query))
        results.append(contentsOf: await neteaseCandidates(query: query))
        results.append(contentsOf: await qqCandidates(query: query))
        results.append(contentsOf: await kugouCandidates(query: query))
        return results.sorted { $0.score > $1.score }
    }

    private func makeResult(
        source: String,
        key: String,
        title: String,
        artist: String,
        duration: TimeInterval,
        score: Double,
        lyrics: SyncedLyrics
    ) -> LyricsSearchResult {
        let preview = lyrics.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text ?? ""
        return LyricsSearchResult(
            id: "\(source)|\(key)",
            source: source,
            title: title.isEmpty ? "未知曲目" : title,
            artist: artist.isEmpty ? "未知歌手" : artist,
            duration: duration,
            preview: preview,
            lyrics: lyrics,
            score: score
        )
    }

    private func lrclibCandidates(query: LyricsQuery) async -> [LyricsSearchResult] {
        var seen = Set<String>()
        var collected: [(score: Double, lyrics: SyncedLyrics, key: String, duration: TimeInterval)] = []
        for variant in searchVariants(for: query).prefix(5) {
            guard let entries = try? await searchEntries(title: variant.title, artist: variant.artist, fuzzy: variant.fuzzy) else { continue }
            for entry in entries {
                let key = entry.id.map(String.init)
                    ?? "\(entry.trackName ?? "")|\(entry.artistName ?? "")|\(entry.duration ?? 0)"
                if seen.contains(key) { continue }
                seen.insert(key)
                if let scored = score(entry: entry, query: query) {
                    collected.append((scored.score, scored.lyrics, key, entry.duration ?? query.duration))
                }
            }
        }
        return collected.sorted { $0.score > $1.score }.prefix(6).map { item in
            makeResult(
                source: "LRCLIB",
                key: item.key,
                title: item.lyrics.title ?? query.title,
                artist: item.lyrics.artist ?? query.artist,
                duration: item.duration,
                score: item.score,
                lyrics: item.lyrics
            )
        }
    }

    private func neteaseCandidates(query: LyricsQuery) async -> [LyricsSearchResult] {
        guard let keyword = neteaseKeywords(for: query).first,
              let url = neteaseSearchURL(keyword: keyword),
              let data = try? await neteaseData(for: url),
              let response = try? JSONDecoder().decode(NESearchResponse.self, from: data),
              let songs = response.result?.songs else { return [] }
        var scored: [(song: NESong, score: Double, artist: String)] = []
        for song in songs {
            let artists = (song.artists ?? []).compactMap { $0.name }.joined(separator: "/")
            let duration = (song.duration ?? 0) / 1000.0
            if let m = scoreMatch(trackName: song.name ?? "", artistName: artists, duration: duration, query: query) {
                scored.append((song, m.total, artists))
            }
        }
        var out: [LyricsSearchResult] = []
        for item in scored.sorted(by: { $0.score > $1.score }).prefix(3) {
            if let lyrics = await neteaseLyrics(song: item.song, query: query) {
                out.append(makeResult(
                    source: "网易云",
                    key: String(item.song.id),
                    title: item.song.name ?? query.title,
                    artist: item.artist,
                    duration: (item.song.duration ?? 0) / 1000.0,
                    score: item.score,
                    lyrics: lyrics
                ))
            }
        }
        return out
    }

    // MARK: - QQ 音乐（公开接口，非官方、可能变动，失败静默）

    private struct QQTrack {
        let mid: String
        let name: String
        let artist: String
        let duration: TimeInterval
        let score: Double
    }

    private func qqSearch(keyword: String) async -> [[String: Any]] {
        guard let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return [] }
        let urlString = "https://c.y.qq.com/soso/fcgi-bin/client_search_cp?ct=24&qqmusic_ver=1298&new_json=1&remoteplace=txt.yqq.song&searchid=0&t=0&aggr=1&cr=1&catZhida=1&lossless=0&flag_qc=0&p=1&n=10&w=\(encoded)&format=json&inCharset=utf8&outCharset=utf-8"
        guard let url = URL(string: urlString),
              let data = await thirdPartyData(url, headers: ["Referer": "https://y.qq.com/"]) else { return [] }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = json["data"] as? [String: Any],
              let songObj = dataObj["song"] as? [String: Any],
              let list = songObj["list"] as? [[String: Any]] else { return [] }
        return list
    }

    private func qqCandidates(query: LyricsQuery) async -> [LyricsSearchResult] {
        let keyword = "\(simplified(cleanTitle(query.title))) \(simplified(cleanArtist(query.artist)))"
            .trimmingCharacters(in: .whitespaces)
        let list = await qqSearch(keyword: keyword)
        var scored: [QQTrack] = []
        for item in list {
            let mid = (item["mid"] as? String) ?? (item["songmid"] as? String) ?? ""
            guard !mid.isEmpty else { continue }
            let name = (item["name"] as? String) ?? (item["title"] as? String) ?? ""
            let singers = (item["singer"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: "/") ?? ""
            let duration = (item["interval"] as? NSNumber)?.doubleValue ?? 0
            if let m = scoreMatch(trackName: name, artistName: singers, duration: duration, query: query) {
                scored.append(QQTrack(mid: mid, name: name, artist: singers, duration: duration, score: m.total))
            }
        }
        var out: [LyricsSearchResult] = []
        for track in scored.sorted(by: { $0.score > $1.score }).prefix(3) {
            guard let raw = await qqLyric(mid: track.mid),
                  let lyrics = validated(
                      raw: raw,
                      entryDuration: track.duration,
                      trackName: track.name,
                      artistName: track.artist,
                      query: query,
                      source: .qq,
                      dropCredits: true
                  ) else { continue }
            out.append(makeResult(
                source: "QQ音乐",
                key: track.mid,
                title: track.name,
                artist: track.artist,
                duration: track.duration,
                score: track.score,
                lyrics: lyrics
            ))
        }
        return out
    }

    private func qqLyric(mid: String) async -> String? {
        let urlString = "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=\(mid)&format=json&nobase64=1&g_tk=5381&loginUin=0&hostUin=0&platform=yqq&needNewCode=0"
        guard let url = URL(string: urlString),
              let data = await thirdPartyData(url, headers: ["Referer": "https://y.qq.com/portal/player.html"]) else { return nil }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var lyric = json["lyric"] as? String, !lyric.isEmpty else { return nil }
        if !lyric.contains("[") {
            // 偶发仍返回 base64：尝试解码
            if let decoded = Data(base64Encoded: lyric), let text = String(data: decoded, encoding: .utf8) {
                lyric = text
            } else {
                return nil
            }
        }
        return decodeHTMLEntities(lyric)
    }

    private func decodeHTMLEntities(_ text: String) -> String {
        var s = text
        let pairs = [
            ("&apos;", "'"), ("&#39;", "'"), ("&quot;", "\""), ("&lt;", "<"),
            ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")
        ]
        for (k, v) in pairs {
            s = s.replacingOccurrences(of: k, with: v)
        }
        return s
    }

    // MARK: - 酷狗（公开接口，非官方、可能变动，失败静默；KRC 加密跳过只用 LRC）

    private struct KugouTrack {
        let hash: String
        let name: String
        let artist: String
        let duration: TimeInterval
        let score: Double
    }

    private func kugouCandidates(query: LyricsQuery) async -> [LyricsSearchResult] {
        let keyword = "\(simplified(cleanTitle(query.title))) \(simplified(cleanArtist(query.artist)))"
            .trimmingCharacters(in: .whitespaces)
        guard let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return [] }
        let urlString = "https://mobilecdn.kugou.com/api/v3/search/song?format=json&keyword=\(encoded)&page=1&pagesize=10&showtype=1"
        guard let url = URL(string: urlString),
              let data = await thirdPartyData(url, headers: ["Referer": "https://m.kugou.com/"]),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = json["data"] as? [String: Any],
              let info = dataObj["info"] as? [[String: Any]] else { return [] }

        var scored: [KugouTrack] = []
        for item in info {
            guard let hash = item["hash"] as? String, !hash.isEmpty else { continue }
            let filename = item["filename"] as? String ?? ""
            var name = item["songname"] as? String ?? ""
            var artist = item["singername"] as? String ?? ""
            if name.isEmpty {
                let parts = filename.components(separatedBy: " - ")
                if parts.count >= 2 {
                    artist = parts[0]
                    name = parts.dropFirst().joined(separator: " - ")
                } else {
                    name = filename
                }
            }
            if artist.isEmpty {
                let parts = filename.components(separatedBy: " - ")
                if parts.count >= 2 { artist = parts[0] }
            }
            let duration = (item["duration"] as? NSNumber)?.doubleValue ?? 0
            if let m = scoreMatch(trackName: name, artistName: artist, duration: duration, query: query) {
                scored.append(KugouTrack(hash: hash, name: name, artist: artist, duration: duration, score: m.total))
            }
        }
        var out: [LyricsSearchResult] = []
        for track in scored.sorted(by: { $0.score > $1.score }).prefix(3) {
            guard let raw = await kugouLyric(hash: track.hash, artist: track.artist, name: track.name, duration: track.duration),
                  let lyrics = validated(
                      raw: raw,
                      entryDuration: track.duration,
                      trackName: track.name,
                      artistName: track.artist,
                      query: query,
                      source: .kugou,
                      dropCredits: true
                  ) else { continue }
            out.append(makeResult(
                source: "酷狗",
                key: track.hash,
                title: track.name,
                artist: track.artist,
                duration: track.duration,
                score: track.score,
                lyrics: lyrics
            ))
        }
        return out
    }

    private func kugouLyric(hash: String, artist: String, name: String, duration: TimeInterval) async -> String? {
        let keyword = "\(artist) - \(name)".trimmingCharacters(in: .whitespaces)
        guard let encKeyword = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchURL = URL(string: "https://krcs.kugou.com/search?ver=1&man=yes&client=mobi&keyword=\(encKeyword)&duration=\(Int(duration * 1000))&hash=\(hash)"),
              let searchData = await thirdPartyData(searchURL, headers: ["Referer": "https://m.kugou.com/"]),
              let searchJSON = try? JSONSerialization.jsonObject(with: searchData) as? [String: Any],
              let candidates = searchJSON["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let rawId = first["id"],
              let accesskey = first["accesskey"] as? String else { return nil }
        let id = "\(rawId)"
        guard let downloadURL = URL(string: "https://lyrics.kugou.com/download?ver=1&client=pc&id=\(id)&accesskey=\(accesskey)&fmt=lrc&charset=utf8"),
              let data = await thirdPartyData(downloadURL, headers: ["Referer": "https://m.kugou.com/"]) else { return nil }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? String, !content.isEmpty,
              let decoded = Data(base64Encoded: content),
              let text = String(data: decoded, encoding: .utf8) else {
            // 少数情况直接返回纯文本 LRC
            if let text = String(data: data, encoding: .utf8), text.contains("[") { return text }
            return nil
        }
        // KRC 加密格式跳过，只用 LRC
        if text.hasPrefix("krc") || (text.contains("krc1") && !text.contains("[00:")) { return nil }
        return text
    }

    private func thirdPartyData(_ url: URL, headers: [String: String]) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        guard let (data, response) = try? await thirdPartySession.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { return nil }
        return data
    }

    // MARK: - 手动绑定持久化

    /// 用户在「搜索歌词」里点选的候选：写入绑定库（按歌名+歌手持久化），并覆盖当前缓存槽位。
    func bind(lyrics: SyncedLyrics, query: LyricsQuery) {
        writeCached(key: cacheKey(for: query), lyrics: lyrics)
        guard let folder = bindingDirectory else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(bindingKey(for: query)).appendingPathExtension("json")
        if let data = try? JSONEncoder().encode(lyrics) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func readBinding(query: LyricsQuery) -> SyncedLyrics? {
        guard let folder = bindingDirectory else { return nil }
        let url = folder.appendingPathComponent(bindingKey(for: query)).appendingPathExtension("json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SyncedLyrics.self, from: data)
    }

    /// 绑定键不含时长：同一首歌的不同 Live / 专辑版时长略有差异也沿用用户选定的歌词。
    private func bindingKey(for query: LyricsQuery) -> String {
        let raw = "\(TrackSnapshot.normalize(query.title))|\(TrackSnapshot.normalize(query.artist))"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 查询词变体与文本归一化

    private func exactGetVariants(for query: LyricsQuery) -> [(title: String, artist: String, useAlbum: Bool)] {
        let cTitle = cleanTitle(query.title)
        let cArtist = cleanArtist(query.artist)
        let pairs: [(String, String, Bool)] = [
            (query.title, query.artist, true),
            (cTitle, cArtist, false),
            (simplified(cTitle), simplified(cArtist), false),
            (traditional(cTitle), traditional(cArtist), false)
        ]
        var out: [(title: String, artist: String, useAlbum: Bool)] = []
        for p in pairs where !p.0.isEmpty && !p.1.isEmpty {
            if !out.contains(where: { $0.title == p.0 && $0.artist == p.1 }) {
                out.append((p.0, p.1, p.2))
            }
        }
        return out
    }

    private func searchVariants(for query: LyricsQuery) -> [SearchVariant] {
        let cTitle = cleanTitle(query.title)
        let cArtist = cleanArtist(query.artist)
        let raw: [(String, String, Bool)] = [
            (query.title, query.artist, false),
            (cTitle, cArtist, false),
            (simplified(cTitle), simplified(cArtist), false),
            (traditional(cTitle), traditional(cArtist), false),
            (simplified(query.title), simplified(query.artist), false),
            (cTitle, "", false),
            (simplified(cTitle), "", false),
            (simplified(cTitle), simplified(cArtist), true),
            (cTitle, cArtist, true)
        ]
        var out: [SearchVariant] = []
        for (t, a, f) in raw where !t.isEmpty {
            if !out.contains(where: { $0.title == t && $0.artist == a && $0.fuzzy == f }) {
                out.append(SearchVariant(title: t, artist: a, fuzzy: f))
            }
        }
        return out
    }

    /// 去掉括号附加信息（(Live) / [Remastered] / （电影主题曲）等）以及「- Live」尾巴。
    private func cleanTitle(_ raw: String) -> String {
        var s = raw
        let patterns = [
            #"\s*[\(\[（【].*?[\)\]）】]"#,
            #"\s*[-–—]\s*(live|remaster(ed)?|acoustic|demo|version|instrumental).*$"#
        ]
        for pattern in patterns {
            s = s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
    }

    /// 只取第一组主歌手（按 / 、 , & feat. ft. 等拆分）。
    private func cleanArtist(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"\s*(?:/|、|,|，|&|\bfeat\.?|\bft\.?)\s*.*$"#
        let cleaned = s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? s : cleaned
    }

    /// 匹配用折叠：繁→简、小写、去括号尾巴、去标点、空格归一。
    private func fold(_ raw: String) -> String {
        var s = simplified(raw).lowercased()
        for pattern in [#"\s*[\(\[（【].*?[\)\]）】]"#, #"\s*[-–—]\s*(remaster(ed)?|live|acoustic|demo|version).*$"#] {
            s = s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "&", with: "and")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " "))
        s = String(s.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })
        return s.split(separator: " ").joined(separator: " ")
    }

    private func simplified(_ raw: String) -> String {
        applyTransform(raw, "Traditional-Simplified")
    }

    private func traditional(_ raw: String) -> String {
        applyTransform(raw, "Simplified-Traditional")
    }

    /// ICU 繁简转换（纯本地，无网络依赖）。
    private func applyTransform(_ raw: String, _ transform: String) -> String {
        raw.applyingTransform(StringTransform(transform), reverse: false) ?? raw
    }

    // MARK: - 结果组装（/api/get）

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

    // MARK: - LRCLIB 网络底层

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
}