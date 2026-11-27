import CryptoKit
import Foundation

struct LyricLine: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var time: TimeInterval
    var text: String
}

struct LyricsDocument: Codable, Sendable {
    var lines: [LyricLine] = []
    var plainLines: [String] = []
    var source: String = "none"
    var instrumental: Bool = false
    var fetchedAt: Date = Date()

    var isEmpty: Bool { lines.isEmpty && plainLines.isEmpty && !instrumental }

    /// True when the timing is derived from the track duration instead of an
    /// actual LRC file. Useful for showing a subtle disclaimer in the UI.
    var isEstimated: Bool = false
}

struct LyricsQuery: Hashable, Sendable {
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval

    var key: String {
        Self.cacheKey(title: title, artist: artist, duration: duration)
    }

    static func cacheKey(title: String, artist: String, duration: TimeInterval) -> String {
        let raw = "\(title.lowercased())|\(artist.lowercased())|\(Int(duration.rounded()))"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

enum LRCParser {
    private static let timestampRegex = try! NSRegularExpression(
        pattern: "\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]",
        options: []
    )

    static func parse(_ text: String) -> [LyricLine] {
        var offset: TimeInterval = 0
        var result: [LyricLine] = []

        if let offsetLine = text.split(separator: "\n").first(where: { $0.lowercased().hasPrefix("[offset:") }),
           let value = offsetLine.split(separator: ":").last?.dropLast() {
            offset = (Double(value) ?? 0) / 1000.0
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            let nsLine = line as NSString
            let matches = timestampRegex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            guard let last = matches.last else { continue }
            var content = nsLine.substring(from: last.range.upperBound)
            content = content.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            content = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { continue }

            for match in matches {
                guard match.numberOfRanges >= 3 else { continue }
                let minutes = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(nsLine.substring(with: match.range(at: 2))) ?? 0
                var fraction: Double = 0
                if match.numberOfRanges > 3, match.range(at: 3).location != NSNotFound {
                    let digits = nsLine.substring(with: match.range(at: 3))
                    fraction = (Double(digits) ?? 0) / pow(10, Double(digits.count))
                }
                let time = max(0, minutes * 60 + seconds + fraction + offset)
                result.append(LyricLine(id: 0, time: time, text: content))
            }
        }

        result.sort { $0.time < $1.time }
        var deduped: [LyricLine] = []
        deduped.reserveCapacity(result.count)
        for var line in result {
            if let previous = deduped.last, abs(previous.time - line.time) < 0.001,
               previous.text == line.text {
                continue
            }
            line.id = deduped.count
            deduped.append(line)
        }
        return deduped
    }

    static func plainLines(from text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("[") }
    }
}

actor LyricsService {
    static let shared = LyricsService()

    private let session: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private var memory: [String: LyricsDocument] = [:]
    private var inFlight: [String: Task<LyricsDocument, Never>] = [:]

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 9
        configuration.timeoutIntervalForResource = 14
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = [
            "User-Agent": "MiniPlayer/1.0 (macOS)",
            "Accept": "application/json"
        ]
        session = URLSession(configuration: configuration)
    }

    func document(for query: LyricsQuery) async -> LyricsDocument {
        if let cached = memory[query.key] {
            return cached
        }
        if let cached = loadFromDisk(key: query.key), !isExpired(cached) {
            memory[query.key] = cached
            return cached
        }
        if let task = inFlight[query.key] {
            return await task.value
        }

        let task = Task<LyricsDocument, Never> { [weak self] in
            guard let self else {
                return LyricsDocument(source: "none")
            }
            return await self.fetch(query)
        }
        inFlight[query.key] = task
        var document = await task.value
        inFlight[query.key] = nil

        if document.isEmpty {
            // Do not hammer the providers for a track that simply has no lyrics.
            document.fetchedAt = Date()
            saveToDisk(document, key: query.key, negative: true)
        } else {
            saveToDisk(document, key: query.key, negative: false)
        }
        memory[query.key] = document
        return document
    }

    func invalidate(_ query: LyricsQuery) async {
        memory.removeValue(forKey: query.key)
        try? FileManager.default.removeItem(at: cacheURL(for: query.key))
    }

    private func fetch(_ query: LyricsQuery) async -> LyricsDocument {
        if Task.isCancelled { return LyricsDocument(source: "none") }

        var document = await fetchFromLRCLIB(query)
        if Task.isCancelled { return document }

        if document.lines.isEmpty && document.plainLines.isEmpty && !document.instrumental {
            if let netease = await fetchFromNetEase(query), !netease.lines.isEmpty {
                document = netease
            }
        }
        return document
    }

    // MARK: - LRCLIB

    private struct LRCLIBRecord: Decodable {
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private func fetchFromLRCLIB(_ query: LyricsQuery) async -> LyricsDocument {
        let title = query.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = query.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return LyricsDocument(source: "none") }

        let firstArtist = Self.firstArtist(artist)
        var candidates: [LRCLIBRecord] = []

        if let exact = await lrclibGet(artist: artist, title: title, album: query.album, duration: query.duration) {
            candidates.append(exact)
        }
        if firstArtist != artist,
           let exact = await lrclibGet(artist: firstArtist, title: title, album: nil, duration: query.duration) {
            candidates.append(exact)
        }
        if candidates.allSatisfy({ $0.syncedLyrics == nil }) {
            candidates.append(contentsOf: await lrclibSearch(title: title, artist: firstArtist))
            if candidates.isEmpty {
                candidates.append(contentsOf: await lrclibSearch(title: title, artist: ""))
            }
        }

        guard !candidates.isEmpty else { return LyricsDocument(source: "none") }

        let scored = candidates.compactMap { record -> (LRCLIBRecord, Int)? in
            let score = Self.score(record: record, query: query)
            return score >= 0 ? (record, score) : nil
        }.sorted { $0.1 > $1.1 }

        guard let best = scored.first?.0 else { return LyricsDocument(source: "none") }

        let instrumental = best.instrumental == true
        let synced = best.syncedLyrics.flatMap { LRCParser.parse($0) } ?? []
        let plainText = best.plainLyrics ?? ""
        let plain = synced.isEmpty ? LRCParser.plainLines(from: plainText) : []

        if synced.isEmpty && plain.isEmpty && !instrumental {
            return LyricsDocument(source: "none")
        }
        return LyricsDocument(
            lines: synced,
            plainLines: plain,
            source: "LRCLIB",
            instrumental: instrumental,
            fetchedAt: Date(),
            isEstimated: false
        )
    }

    private func lrclibGet(artist: String, title: String, album: String?, duration: TimeInterval) async -> LRCLIBRecord? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        var items = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title)
        ]
        if let album, !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if duration > 1 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        components?.queryItems = items
        guard let url = components?.url else { return nil }
        return await requestJSON(url, as: LRCLIBRecord.self)
    }

    private func lrclibSearch(title: String, artist: String) async -> [LRCLIBRecord] {
        var components = URLComponents(string: "https://lrclib.net/api/search")
        var items = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty { items.append(URLQueryItem(name: "artist_name", value: artist)) }
        components?.queryItems = items
        guard let url = components?.url else { return [] }
        return await requestJSON(url, as: [LRCLIBRecord].self) ?? []
    }

    private static func score(record: LRCLIBRecord, query: LyricsQuery) -> Int {
        var score = 0
        if record.syncedLyrics?.isEmpty == false { score += 100 }
        if record.plainLyrics?.isEmpty == false { score += 5 }
        if normalize(record.trackName ?? "") == normalize(query.title) { score += 35 }
        else if normalize(record.trackName ?? "").contains(normalize(query.title)) { score += 12 }

        let candidateArtist = normalize(record.artistName ?? "")
        let queryArtist = normalize(query.artist)
        if candidateArtist == queryArtist { score += 20 }
        else if !queryArtist.isEmpty && (candidateArtist.contains(queryArtist) || queryArtist.contains(candidateArtist)) {
            score += 12
        }

        let duration = record.duration ?? 0
        if duration > 0 && query.duration > 0 {
            let diff = abs(duration - query.duration)
            if diff <= 2 { score += 25 }
            else if diff <= 5 { score += 15 }
            else if diff <= 10 { score += 5 }
            else { score -= 22 }
        }
        if normalize(record.albumName ?? "") == normalize(query.album) { score += 5 }
        if record.instrumental == true { score += 2 }
        return score
    }

    // MARK: - NetEase (secondary source, good coverage of Russian releases)

    private struct NetEaseSearch: Decodable {
        struct Result: Decodable {
            let songs: [Song]?
        }
        struct Song: Decodable {
            let id: Int
            let name: String?
            let duration: Double?
            let artists: [Artist]?
            struct Artist: Decodable { let name: String? }
        }
        let result: Result?
    }

    private struct NetEaseLyrics: Decodable {
        struct LRC: Decodable { let lyric: String? }
        let lrc: LRC?
    }

    private func fetchFromNetEase(_ query: LyricsQuery) async -> LyricsDocument? {
        let artist = Self.firstArtist(query.artist)
        let searchText = [query.title, artist].filter { !$0.isEmpty }.joined(separator: " ")
        guard !searchText.isEmpty else { return nil }

        var components = URLComponents(string: "https://music.163.com/api/search/get")
        components?.queryItems = [
            URLQueryItem(name: "s", value: searchText),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let url = components?.url,
              let search = await requestJSON(url, as: NetEaseSearch.self, referer: "https://music.163.com/"),
              let songs = search.result?.songs, !songs.isEmpty else {
            return nil
        }

        let ranked = songs.compactMap { song -> (NetEaseSearch.Song, Int)? in
            var score = 0
            if Self.normalize(song.name ?? "") == Self.normalize(query.title) { score += 30 }
            let songArtist = Self.normalize(song.artists?.compactMap(\.name).joined(separator: ", ") ?? "")
            if !query.artist.isEmpty && (songArtist.contains(Self.normalize(artist)) || Self.normalize(artist).contains(songArtist)) {
                score += 15
            }
            if let duration = song.duration, query.duration > 0 {
                let diff = abs(duration / 1000 - query.duration)
                if diff <= 3 { score += 30 }
                else if diff <= 8 { score += 10 }
                else { score -= 20 }
            }
            return score > 20 ? (song, score) : nil
        }.sorted { $0.1 > $1.1 }

        for (song, _) in ranked.prefix(3) {
            var lyricComponents = URLComponents(string: "https://music.163.com/api/song/lyric")
            lyricComponents?.queryItems = [
                URLQueryItem(name: "id", value: String(song.id)),
                URLQueryItem(name: "lv", value: "1"),
                URLQueryItem(name: "kv", value: "1"),
                URLQueryItem(name: "tv", value: "-1")
            ]
            guard let lyricURL = lyricComponents?.url,
                  let response = await requestJSON(lyricURL, as: NetEaseLyrics.self, referer: "https://music.163.com/"),
                  let lyric = response.lrc?.lyric else { continue }
            let lines = LRCParser.parse(lyric)
            if !lines.isEmpty {
                return LyricsDocument(
                    lines: lines,
                    plainLines: [],
                    source: "NetEase",
                    instrumental: false,
                    fetchedAt: Date(),
                    isEstimated: false
                )
            }
        }
        return nil
    }

    // MARK: - Networking

    private func requestJSON<T: Decodable>(_ url: URL, as type: T.Type, referer: String? = nil) async -> T? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if let referer { request.setValue(referer, forHTTPHeaderField: "Referer") }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            return try decoder.decode(type, from: data)
        } catch {
            return nil
        }
    }

    // MARK: - Helpers

    private static func firstArtist(_ artist: String) -> String {
        let separators = [",", "&", " feat", " feat.", " ft.", " ft ", " x ", " × "]
        var result = artist
        for separator in separators {
            if let range = result.range(of: separator, options: .caseInsensitive) {
                result = String(result[..<range.lowerBound])
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalize(_ text: String) -> String {
        var value = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        value = value.replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: "\\[[^]]*\\]", with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: " ", options: .regularExpression)
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Cache

    private func cacheURL(for key: String) -> URL {
        AppPaths.lyricsCache.appendingPathComponent("\(key).json")
    }

    private func loadFromDisk(key: String) -> LyricsDocument? {
        guard let data = try? Data(contentsOf: cacheURL(for: key)) else { return nil }
        return try? decoder.decode(LyricsDocument.self, from: data)
    }

    private func saveToDisk(_ document: LyricsDocument, key: String, negative: Bool) {
        guard let data = try? encoder.encode(document) else { return }
        try? data.write(to: cacheURL(for: key), options: .atomic)
    }

    private func isExpired(_ document: LyricsDocument) -> Bool {
        let age = Date().timeIntervalSince(document.fetchedAt)
        if document.isEmpty { return age > 6 * 3600 }
        return age > 30 * 24 * 3600
    }
}
