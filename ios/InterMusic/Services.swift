import AVFoundation
import Combine
import Foundation
import MediaPlayer
import Network
import SwiftUI
import UIKit

enum CatalogError: LocalizedError {
    case invalidResponse
    case importFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Le catalogue est momentanément indisponible."
        case .importFailed(let msg):
            return msg
        }
    }
}

// MARK: - InnerTube Service (Search + Direct Audio Stream)

actor InnerTubeService {
    static let shared = InnerTubeService()

    private let webUA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36"
    private let visionOSUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    private let cacheKey = "intermusic.ios.ytcache.v5"
    private var idCache: [String: [String]] = [:]
    private var visitorData: String = ""
    private var visitorExpiresAt: Date = .distantPast

    private let junkWords: [String] = [
        "karaoke", "instrumental", "8d audio", "8d", "slowed", "reverb", "nightcore",
        "sped up", "speed up", "reaction", "tutorial", "cover", "live", "concert",
        "acoustic", "acoustique", "remix", "mashup", "bass boosted", "extended",
        "piano", "lofi", "version", "skyrock", "session", "freestyle"
    ]

    init() {
        if let data = UserDefaults.standard.data(forKey: "intermusic.ios.ytcache.v5"),
           let saved = try? JSONDecoder().decode([String: [String]].self, from: data) {
            idCache = saved
        }
    }

    func clearCache() {
        idCache.removeAll()
        UserDefaults.standard.removeObject(forKey: cacheKey)
    }

    private func saveCache() {
        if idCache.count > 500 {
            let trimmed = Dictionary(uniqueKeysWithValues: Array(idCache.prefix(400)))
            idCache = trimmed
        }
        if let data = try? JSONEncoder().encode(idCache) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    struct ResolvedAudio {
        let url: URL
        let duration: TimeInterval
        let videoId: String
    }

    func resolveTrackAudio(track: Track) async -> ResolvedAudio? {
        let ids = await searchVideoIds(title: track.title, artist: track.artist, duration: track.duration)
        for videoId in ids.prefix(4) {
            if let audio = await resolveAudioURL(videoId: videoId) {
                return audio
            }
        }
        return nil
    }

    func searchVideoIds(title: String, artist: String, duration: Int) async -> [String] {
        let cleaned = Self.cleanName(title)
        let q = "\(artist) \(cleaned) audio"
        let key = "\(q.lowercased())::\(duration)"
        if let cached = idCache[key], !cached.isEmpty {
            return cached
        }

        async let primary = (try? fetchSearchVideos(query: q)) ?? []
        async let secondary = (try? fetchSearchVideos(query: "\(artist) \(cleaned) lyrics")) ?? []
        let all = await primary + secondary

        let ranked = rankVideos(all, title: cleaned, artist: artist, targetDur: duration)
        var finalIds = ranked
        if finalIds.isEmpty {
            var seen = Set<String>()
            finalIds = all.filter { v in
                guard !v.id.isEmpty, !seen.contains(v.id) else { return false }
                seen.insert(v.id)
                if duration > 0 && v.duration > 0 {
                    return v.duration >= 30 && abs(v.duration - duration) <= 35
                }
                return v.duration == 0 || v.duration <= 600
            }.prefix(10).map(\.id)
        }
        if !finalIds.isEmpty {
            idCache[key] = finalIds
            saveCache()
        }
        return finalIds
    }

    private struct YTVideo {
        let id: String
        let title: String
        let author: String
        let duration: Int
    }

    private func fetchSearchVideos(query: String) async throws -> [YTVideo] {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false") else { return [] }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")

        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20240101.00.00",
                    "hl": "fr"
                ]
            ],
            "query": query,
            "params": "EgIQAQ%3D%3D"
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }

        var results: [YTVideo] = []
        extractVideos(from: json, into: &results)
        return results
    }

    private func extractVideos(from node: Any, into out: inout [YTVideo]) {
        if let dict = node as? [String: Any] {
            if let vr = dict["videoRenderer"] as? [String: Any],
               let vid = vr["videoId"] as? String {
                let runs = (vr["title"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
                let title = runs.compactMap { $0["text"] as? String }.joined()
                let ownerRuns = (vr["ownerText"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
                let author = ownerRuns.first?["text"] as? String ?? ""
                let lenText = (vr["lengthText"] as? [String: Any])?["simpleText"] as? String ?? ""
                out.append(YTVideo(id: vid, title: title, author: author, duration: Self.parseLength(lenText)))
                return
            }
            for val in dict.values {
                extractVideos(from: val, into: &out)
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                extractVideos(from: item, into: &out)
            }
        }
    }

    private func rankVideos(_ videos: [YTVideo], title: String, artist: String, targetDur: Int) -> [String] {
        let stopWords: Set<String> = ["feat", "ft", "with", "version", "edit", "radio", "remaster", "remastered", "original", "mix"]
        let tWords = Self.words(title).filter { !stopWords.contains($0) }
        let aWords = Array(Self.words(artist))
        let nt = Self.norm(title)
        let mainArtist = Self.norm(artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first ?? artist)

        var seen = Set<String>()
        var scored: [(id: String, score: Double)] = []

        for v in videos {
            if v.id.isEmpty || seen.contains(v.id) { continue }
            seen.insert(v.id)

            let vt = Self.norm(v.title)
            let va = Self.norm(v.author)
            let vtW = Self.words(v.title)
            let combinedW = vtW.union(Self.words(v.author))

            let padded = " \(vt) \(va) "
            if junkWords.contains(where: { padded.contains(" \($0) ") && !nt.contains($0) }) { continue }
            if targetDur > 45 && v.duration > 0 && (v.duration < 35 || abs(v.duration - targetDur) > 45) { continue }

            let matchedTitle = tWords.filter { vtW.contains($0) }.count
            if !tWords.isEmpty && Double(matchedTitle) / Double(tWords.count) < 0.7 { continue }

            let matchedArtist = aWords.filter { combinedW.contains($0) }.count
            let isTopic = va.hasSuffix(" topic") && !mainArtist.isEmpty && va.hasPrefix(mainArtist)
            if !aWords.isEmpty && matchedArtist == 0 && !isTopic { continue }

            var score = (Double(matchedTitle) / Double(max(1, tWords.count))) * 40.0
                + (Double(matchedArtist) / Double(max(1, aWords.count))) * 25.0
            if vt.contains(nt) { score += 15 }
            if isTopic {
                score += 45
            } else if !mainArtist.isEmpty && (va == mainArtist || va.hasPrefix(mainArtist + " ") || va.contains("vevo")) {
                score += 25
            } else if va.contains("official") || va.contains("officiel") {
                score += 10
            }

            if vt.contains("clip") || vt.contains("music video") || vt.contains("official video") {
                score -= 15
            } else if vt.contains("audio") || vt.contains("visualizer") {
                score += 10
            }

            if targetDur > 0 && v.duration > 0 {
                let diff = abs(v.duration - targetDur)
                score += diff <= 2 ? 40 : diff <= 5 ? 30 : diff <= 10 ? 15 : diff <= 20 ? 0 : -40
            }
            scored.append((v.id, score))
        }

        return scored.sorted { $0.score > $1.score }.prefix(12).map(\.id)
    }

    private func getVisitorData() async -> String {
        if !visitorData.isEmpty && Date() < visitorExpiresAt {
            return visitorData
        }
        guard let url = URL(string: "https://www.youtube.com/sw.js_data") else { return visitorData }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let txt = String(data: data, encoding: .utf8),
           let range = txt.range(of: #"Cg[s-v][A-Za-z0-9_-]{20,}(?:%3D|=){0,2}"#, options: .regularExpression) {
            visitorData = String(txt[range])
            visitorExpiresAt = Date().addingTimeInterval(6 * 3600)
        }
        return visitorData
    }

    private func resolveAudioURL(videoId: String) async -> ResolvedAudio? {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else { return nil }
        let vData = await getVisitorData()

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(visionOSUA, forHTTPHeaderField: "User-Agent")
        req.setValue("101", forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue("1.02", forHTTPHeaderField: "X-YouTube-Client-Version")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")

        let body: [String: Any] = [
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true,
            "context": [
                "client": [
                    "clientName": "VISIONOS",
                    "clientVersion": "1.02",
                    "hl": "fr",
                    "gl": "FR",
                    "visitorData": vData,
                    "userAgent": visionOSUA,
                    "osName": "visionOS",
                    "osVersion": "26.5.23O471",
                    "deviceMake": "Apple",
                    "deviceModel": "RealityDevice17,1"
                ]
            ]
        ]

        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        req.httpBody = httpBody

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let playability = json["playabilityStatus"] as? [String: Any],
              playability["status"] as? String == "OK",
              let streaming = json["streamingData"] as? [String: Any],
              let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] else {
            return nil
        }

        // On iOS, AVPlayer natively plays audio/mp4 (AAC, e.g. itag 140/139). Prioritize non-DRC audio/mp4.
        let candidates = adaptive.compactMap { f -> (url: URL, score: Int)? in
            guard let mime = f["mimeType"] as? String,
                  mime.hasPrefix("audio/"),
                  let urlStr = f["url"] as? String,
                  let streamURL = URL(string: urlStr) else {
                return nil
            }
            let isMP4 = mime.contains("audio/mp4")
            let isDrc = (f["isDrc"] as? Bool == true) || ((f["xtags"] as? String)?.lowercased().contains("drc") == true)
            let bitrate = (f["averageBitrate"] as? Int) ?? (f["bitrate"] as? Int) ?? 0
            let score = (isMP4 ? 20_000_000 : 0) + (isDrc ? -10_000_000 : 0) + bitrate
            return (streamURL, score)
        }.sorted { $0.score > $1.score }

        let duration = Double((json["videoDetails"] as? [String: Any])?["lengthSeconds"] as? String ?? "") ?? 0

        for cand in candidates.prefix(3) {
            var headReq = URLRequest(url: cand.url)
            headReq.httpMethod = "HEAD"
            headReq.timeoutInterval = 5
            if let (_, headResp) = try? await URLSession.shared.data(for: headReq),
               let code = (headResp as? HTTPURLResponse)?.statusCode,
               (200..<400).contains(code) {
                return ResolvedAudio(url: cand.url, duration: duration, videoId: videoId)
            }
        }
        return nil
    }

    static func cleanName(_ s: String) -> String {
        var out = s
        out = out.replacingOccurrences(
            of: #"\((?:feat\.?|ft\.?|with|remaster(?:ed)?|live|deluxe|version|edit|radio)[^)]*\)"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        out = out.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func norm(_ s: String) -> String {
        let folded = s.lowercased().folding(options: .diacriticInsensitive, locale: .current)
        let alnum = folded.replacingOccurrences(of: #"[^a-z0-9\s]"#, with: " ", options: .regularExpression)
        return alnum.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func words(_ s: String) -> Set<String> {
        Set(norm(s).split(separator: " ").map(String.init).filter { $0.count > 1 })
    }

    private static func parseLength(_ txt: String) -> Int {
        let parts = txt.split(separator: ":").compactMap { Int($0) }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        return 0
    }
}

// MARK: - Lyrics Service (LRCLIB)

actor LyricsService {
    static let shared = LyricsService()
    private var cache: [String: TrackLyrics] = [:]

    private struct LrcLibResponse: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
        let instrumental: Bool?
        let duration: Double?
    }

    func fetchLyrics(for track: Track) async -> TrackLyrics? {
        let cleanTitle = InnerTubeService.cleanName(track.title)
        let cleanArtist = InnerTubeService.cleanName(track.artist)
        let key = "\(cleanArtist.lowercased())::\(cleanTitle.lowercased())::\(track.duration)"
        if let cached = cache[key] { return cached }

        var hit: LrcLibResponse?

        var getComps = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "artist_name", value: cleanArtist),
            URLQueryItem(name: "track_name", value: cleanTitle),
        ]
        if !track.album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: InnerTubeService.cleanName(track.album)))
        }
        if track.duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(track.duration)))
        }
        getComps.queryItems = items

        if let url = getComps.url {
            var req = URLRequest(url: url)
            req.timeoutInterval = 6
            req.setValue("InterMusic-iOS/1.0", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200 {
                hit = try? JSONDecoder().decode(LrcLibResponse.self, from: data)
            }
        }

        if hit == nil || (hit?.syncedLyrics ?? "").isEmpty {
            var searchComps = URLComponents(string: "https://lrclib.net/api/search")!
            searchComps.queryItems = [
                URLQueryItem(name: "track_name", value: cleanTitle),
                URLQueryItem(name: "artist_name", value: cleanArtist),
            ]
            if let url = searchComps.url {
                var req = URLRequest(url: url)
                req.timeoutInterval = 6
                req.setValue("InterMusic-iOS/1.0", forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   let list = try? JSONDecoder().decode([LrcLibResponse].self, from: data),
                   !list.isEmpty {
                    let target = Double(track.duration)
                    let synced = list
                        .filter { !($0.syncedLyrics ?? "").isEmpty }
                        .sorted { abs(($0.duration ?? target) - target) < abs(($1.duration ?? target) - target) }
                    hit = synced.first ?? hit ?? list.first(where: { !($0.plainLyrics ?? "").isEmpty })
                }
            }
        }

        guard let found = hit else { return nil }
        let parsed = TrackLyrics(
            syncedLines: Self.parseLrc(found.syncedLyrics ?? ""),
            plain: found.plainLyrics ?? "",
            instrumental: found.instrumental ?? false
        )
        cache[key] = parsed
        return parsed
    }

    static func parseLrc(_ lrc: String) -> [LrcLine] {
        guard !lrc.isEmpty else { return [] }
        let regex = try? NSRegularExpression(pattern: #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#)
        var out: [(TimeInterval, String)] = []

        for rawLine in lrc.components(separatedBy: .newlines) {
            let ns = rawLine as NSString
            let matches = regex?.matches(in: rawLine, range: NSRange(location: 0, length: ns.length)) ?? []
            if matches.isEmpty { continue }
            let text = rawLine.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            for m in matches {
                let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let sec = Double(ns.substring(with: m.range(at: 2))) ?? 0
                var ms: Double = 0
                if m.range(at: 3).location != NSNotFound {
                    let frac = ns.substring(with: m.range(at: 3)).padding(toLength: 3, withPad: "0", startingAt: 0)
                    ms = (Double(frac) ?? 0) / 1000.0
                }
                out.append((min * 60 + sec + ms, text))
            }
        }
        return out.sorted { $0.0 < $1.0 }.enumerated().map { idx, item in
            LrcLine(id: idx, time: item.0, text: item.1)
        }
    }
}

// MARK: - Playlist Importer (Spotify & Deezer)

struct PlaylistImporter {
    private static let ua = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36"

    static func importFromURL(_ raw: String) async throws -> UserPlaylist {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var targetString = trimmed
        if matchLink(targetString) == nil, let url = URL(string: trimmed) {
            var req = URLRequest(url: url)
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               let finalURL = resp.url?.absoluteString {
                targetString = finalURL
            }
        }

        guard let (site, kind, id) = matchLink(targetString) else {
            throw CatalogError.importFailed("Lien non reconnu. Colle un lien Spotify ou Deezer (playlist ou album).")
        }

        if site == "deezer" {
            return try await importDeezer(kind: kind, id: id)
        } else {
            return try await importSpotify(kind: kind, id: id)
        }
    }

    private static func matchLink(_ text: String) -> (String, String, String)? {
        let pattern = #"(spotify|deezer)\.com\/(?:[\w-]+\/)*(playlist|album)\/(\w+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r1 = Range(m.range(at: 1), in: text),
              let r2 = Range(m.range(at: 2), in: text),
              let r3 = Range(m.range(at: 3), in: text) else {
            return nil
        }
        return (String(text[r1]), String(text[r2]), String(text[r3]))
    }

    private static func importDeezer(kind: String, id: String) async throws -> UserPlaylist {
        guard let infoURL = URL(string: "https://api.deezer.com/\(kind)/\(id)") else {
            throw CatalogError.importFailed("URL Deezer invalide.")
        }
        let (infoData, _) = try await URLSession.shared.data(from: infoURL)
        guard let info = try? JSONSerialization.jsonObject(with: infoData) as? [String: Any],
              info["error"] == nil else {
            throw CatalogError.importFailed("Playlist ou album Deezer introuvable.")
        }

        let name = info["title"] as? String ?? "Playlist Deezer"
        let coverStr = (info["picture_xl"] as? String) ?? (info["cover_xl"] as? String) ?? ""
        let coverURL = URL(string: coverStr)

        var tracks: [Track] = []
        var nextURL: String? = "https://api.deezer.com/\(kind)/\(id)/tracks?limit=200&index=0"
        var guardCount = 0
        while let current = nextURL, let url = URL(string: current), guardCount < 25 {
            guardCount += 1
            let (pageData, _) = try await URLSession.shared.data(from: url)
            guard let page = try? JSONSerialization.jsonObject(with: pageData) as? [String: Any],
                  page["error"] == nil,
                  let items = page["data"] as? [[String: Any]] else {
                break
            }
            for t in items {
                let tid = (t["id"] as? Int).map(String.init) ?? UUID().uuidString
                let title = t["title"] as? String ?? ""
                let artistDict = t["artist"] as? [String: Any]
                let artistName = artistDict?["name"] as? String ?? "Artiste inconnu"
                let artistId = (artistDict?["id"] as? Int).map(String.init) ?? ""
                let albumDict = t["album"] as? [String: Any]
                let albumTitle = albumDict?["title"] as? String ?? name
                let artStr = (albumDict?["cover_big"] as? String) ?? coverStr
                let previewStr = t["preview"] as? String ?? ""
                let dur = t["duration"] as? Int ?? 0
                tracks.append(Track(
                    id: tid,
                    title: title,
                    artist: artistName,
                    artistId: artistId,
                    album: albumTitle,
                    artworkURL: URL(string: artStr) ?? coverURL,
                    previewURL: URL(string: previewStr),
                    duration: dur
                ))
            }
            nextURL = page["next"] as? String
        }

        return UserPlaylist(id: "dz-\(id)", name: name, source: "Deezer", artworkURL: coverURL, tracks: tracks)
    }

    private static func importSpotify(kind: String, id: String) async throws -> UserPlaylist {
        guard let url = URL(string: "https://open.spotify.com/embed/\(kind)/\(id)") else {
            throw CatalogError.importFailed("URL Spotify invalide.")
        }
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let html = String(data: data, encoding: .utf8),
              let startRange = html.range(of: #"<script id="__NEXT_DATA__" type="application/json">"#),
              let endRange = html.range(of: "</script>", range: startRange.upperBound..<html.endIndex) else {
            throw CatalogError.importFailed("Impossible de lire la playlist Spotify.")
        }

        let jsonStr = String(html[startRange.upperBound..<endRange.lowerBound])
        guard let jsonData = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let state = pageProps["state"] as? [String: Any],
              let stateData = state["data"] as? [String: Any],
              let entity = stateData["entity"] as? [String: Any],
              let trackList = entity["trackList"] as? [[String: Any]] else {
            throw CatalogError.importFailed("Playlist Spotify introuvable.")
        }

        let name = (entity["name"] as? String) ?? (entity["title"] as? String) ?? "Playlist Spotify"
        let sources = ((entity["coverArt"] as? [String: Any])?["sources"] as? [[String: Any]]) ?? []
        let coverStr = sources.last?["url"] as? String ?? ""
        let coverURL = URL(string: coverStr)

        let tracks = trackList.map { t -> Track in
            let uid = (t["uid"] as? String) ?? (t["uri"] as? String) ?? UUID().uuidString
            let title = t["title"] as? String ?? ""
            let artist = t["subtitle"] as? String ?? "Artiste inconnu"
            let durMs = t["duration"] as? Int ?? 0
            return Track(
                id: uid,
                title: title,
                artist: artist,
                album: name,
                artworkURL: coverURL,
                previewURL: nil,
                duration: durMs / 1000
            )
        }

        return UserPlaylist(id: "sp-\(id)", name: name, source: "Spotify", artworkURL: coverURL, tracks: tracks)
    }
}

// MARK: - Deezer Catalog Service & ViewModel

struct CatalogService {
    private let baseURL = URL(string: "https://api.deezer.com/")!

    func tracks(path: String) async throws -> [Track] {
        try await fetch(path: path, as: CatalogResponse<CatalogTrack>.self).data.map(\.track)
    }

    func albums(path: String) async throws -> [Album] {
        try await fetch(path: path, as: CatalogResponse<CatalogAlbum>.self).data.map(\.album)
    }

    func artists(path: String) async throws -> [Artist] {
        try await fetch(path: path, as: CatalogResponse<CatalogArtist>.self).data.map(\.artist)
    }

    func fetchRelatedTracks(seed: Track, excluding ids: Set<String>) async -> [Track] {
        var artistId = seed.artistId
        if artistId.isEmpty && !seed.artist.isEmpty {
            let encoded = seed.artist.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? seed.artist
            if let found = try? await artists(path: "search/artist?q=\(encoded)&limit=1").first {
                artistId = found.id
            }
        }

        var candidates: [Track] = []
        if !artistId.isEmpty {
            async let top = (try? tracks(path: "artist/\(artistId)/top?limit=8")) ?? []
            async let related = (try? artists(path: "artist/\(artistId)/related?limit=6")) ?? []
            let (topList, relArtists) = await (top, related)
            candidates.append(contentsOf: topList)

            for ra in relArtists.shuffled().prefix(2) {
                if let raTop = try? await tracks(path: "artist/\(ra.id)/top?limit=6") {
                    candidates.append(contentsOf: raTop)
                }
            }
        }

        var seen = ids
        var unique: [Track] = []
        for t in candidates.shuffled() {
            if !seen.contains(t.id) {
                seen.insert(t.id)
                unique.append(t)
            }
        }

        if unique.isEmpty {
            let chart = (try? await tracks(path: "chart/0/tracks?limit=25")) ?? []
            unique = chart.filter { !seen.contains($0.id) }.shuffled()
        }
        return Array(unique.prefix(15))
    }

    private func fetch<Response: Decodable>(path: String, as type: Response.Type) async throws -> Response {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else {
            throw CatalogError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw CatalogError.invalidResponse
        }
        return try JSONDecoder().decode(type, from: data)
    }
}

@MainActor
final class CatalogViewModel: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var albums: [Album] = []
    @Published private(set) var artists: [Artist] = []
    @Published private(set) var selectedGenre: Genre?
    @Published private(set) var searchTracks: [Track] = []
    @Published private(set) var searchAlbums: [Album] = []
    @Published private(set) var searchArtists: [Artist] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    let service = CatalogService()
    private var searchTask: Task<Void, Never>?

    func loadHome(genre: Genre? = nil) async {
        selectedGenre = genre
        isLoading = true
        defer { isLoading = false }

        let gid = genre?.id ?? 0
        async let fetchedTracks = try? service.tracks(path: "chart/\(gid)/tracks?limit=25")
        async let fetchedAlbums = try? service.albums(path: "chart/\(gid)/albums?limit=15")
        async let fetchedArtists = try? service.artists(path: "chart/\(gid)/artists?limit=15")

        let (newTracks, newAlbums, newArtists) = await (fetchedTracks, fetchedAlbums, fetchedArtists)
        tracks = newTracks ?? []
        albums = newAlbums ?? []
        artists = newArtists ?? []
        errorMessage = tracks.isEmpty && albums.isEmpty && artists.isEmpty
            ? CatalogError.invalidResponse.localizedDescription
            : nil
    }

    func search(_ query: String) {
        searchTask?.cancel()
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else {
            searchTracks = []
            searchAlbums = []
            searchArtists = []
            return
        }

        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+#"))
            let encoded = term.addingPercentEncoding(withAllowedCharacters: allowed) ?? term

            async let t = (try? service.tracks(path: "search/track?q=\(encoded)&limit=25")) ?? []
            async let a = (try? service.albums(path: "search/album?q=\(encoded)&limit=10")) ?? []
            async let ar = (try? service.artists(path: "search/artist?q=\(encoded)&limit=10")) ?? []

            let (resT, resA, resAr) = await (t, a, ar)
            guard !Task.isCancelled else { return }
            searchTracks = resT
            searchAlbums = resA
            searchArtists = resAr
        }
    }

    func tracksForAlbum(_ album: Album) async throws -> [Track] {
        try await service.tracks(path: "album/\(album.id)/tracks?limit=50")
    }

    func artistDetails(_ artist: Artist) async -> (tracks: [Track], albums: [Album], related: [Artist]) {
        async let t = (try? service.tracks(path: "artist/\(artist.id)/top?limit=20")) ?? []
        async let a = (try? service.albums(path: "artist/\(artist.id)/albums?limit=15")) ?? []
        async let r = (try? service.artists(path: "artist/\(artist.id)/related?limit=10")) ?? []
        return await (t, a, r)
    }

    func dismissError() {
        errorMessage = nil
    }
}

// MARK: - Settings Store

@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet { save() }
    }

    private let key = "intermusic.ios.settings.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: "intermusic.ios.settings.v1"),
           let saved = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = saved
        } else {
            settings = AppSettings()
        }
    }

    var accentColor: Color {
        Color(hex: settings.accentHex)
    }

    func applyEqPreset(_ preset: EqPreset) {
        settings.eqBands = preset.values
        settings.eqEnabled = true
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - Music Library (Favorites, Playlists, History)

@MainActor
final class MusicLibrary: ObservableObject {
    @Published private(set) var favorites: [Track] = []
    @Published private(set) var playlists: [UserPlaylist] = []
    @Published private(set) var history: [Track] = []

    private let favKey = "intermusic.ios.favorites"
    private let plKey = "intermusic.ios.playlists"
    private let histKey = "intermusic.ios.history"

    init() {
        if let data = UserDefaults.standard.data(forKey: favKey),
           let saved = try? JSONDecoder().decode([Track].self, from: data) {
            favorites = saved
        }
        if let data = UserDefaults.standard.data(forKey: plKey),
           let saved = try? JSONDecoder().decode([UserPlaylist].self, from: data) {
            playlists = saved
        }
        if let data = UserDefaults.standard.data(forKey: histKey),
           let saved = try? JSONDecoder().decode([Track].self, from: data) {
            history = saved
        }
    }

    func contains(_ track: Track) -> Bool {
        favorites.contains { $0.id == track.id }
    }

    func toggleFavorite(_ track: Track) {
        if contains(track) {
            favorites.removeAll { $0.id == track.id }
        } else {
            favorites.insert(track, at: 0)
        }
        save(favorites, key: favKey)
    }

    func createPlaylist(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pl = UserPlaylist(id: UUID().uuidString, name: trimmed, source: "Locale", artworkURL: nil, tracks: [])
        playlists.insert(pl, at: 0)
        save(playlists, key: plKey)
    }

    func addImportedPlaylist(_ playlist: UserPlaylist) {
        playlists.removeAll { $0.id == playlist.id }
        playlists.insert(playlist, at: 0)
        save(playlists, key: plKey)
    }

    func deletePlaylist(_ playlist: UserPlaylist) {
        playlists.removeAll { $0.id == playlist.id }
        save(playlists, key: plKey)
    }

    func addTrack(_ track: Track, to playlistId: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        if !playlists[idx].tracks.contains(where: { $0.id == track.id }) {
            playlists[idx].tracks.append(track)
            if playlists[idx].artworkURL == nil {
                playlists[idx].artworkURL = track.artworkURL
            }
            save(playlists, key: plKey)
        }
    }

    func removeTrack(_ track: Track, from playlistId: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        playlists[idx].tracks.removeAll { $0.id == track.id }
        save(playlists, key: plKey)
    }

    func recordPlay(_ track: Track) {
        history.removeAll { $0.id == track.id }
        history.insert(track, at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        save(history, key: histKey)
    }

    func clearHistory() {
        history.removeAll()
        UserDefaults.standard.removeObject(forKey: histKey)
    }

    func wipeAll() {
        favorites.removeAll()
        playlists.removeAll()
        history.removeAll()
        UserDefaults.standard.removeObject(forKey: favKey)
        UserDefaults.standard.removeObject(forKey: plKey)
        UserDefaults.standard.removeObject(forKey: histKey)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - Music Player (Queue, InnerTube, Radio, Sleep Timer, Lock Screen)

@MainActor
final class MusicPlayer: ObservableObject {
    @Published private(set) var queue: [Track] = []
    @Published private(set) var currentIndex: Int = -1
    @Published private(set) var isPlaying = false
    @Published private(set) var isResolving = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isShuffled = false
    @Published private(set) var repeatMode: RepeatMode = .off
    @Published private(set) var activeSourceLabel: String = ""
    @Published private(set) var sleepTimerEnd: Date?
    @Published var errorMessage: String?

    var currentTrack: Track? {
        guard currentIndex >= 0 && currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    private let player = AVPlayer()
    private let catalogService = CatalogService()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var playTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var isSeeking = false

    weak var settingsStore: SettingsStore?
    weak var library: MusicLibrary?

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        setupRemoteCommands()

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self, !self.isSeeking else { return }
            let sec = time.seconds
            if sec.isFinite && sec >= 0 {
                self.currentTime = sec
            }
            if let itemDuration = self.player.currentItem?.duration.seconds,
               self.duration <= 0,
               itemDuration.isFinite, itemDuration > 1, itemDuration < 36000 {
                self.duration = itemDuration
            }
            self.updateNowPlayingElapsed()
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let failObserver { NotificationCenter.default.removeObserver(failObserver) }
    }

    func play(_ track: Track, in list: [Track]? = nil) {
        if let list, !list.isEmpty {
            queue = list
            currentIndex = list.firstIndex(where: { $0.id == track.id }) ?? 0
        } else if let idx = queue.firstIndex(where: { $0.id == track.id }) {
            currentIndex = idx
        } else {
            queue = [track]
            currentIndex = 0
        }
        startCurrentTrack()
    }

    func playNext(_ track: Track) {
        if queue.isEmpty {
            play(track)
            return
        }
        let insertAt = min(currentIndex + 1, queue.count)
        queue.insert(track, at: insertAt)
    }

    func enqueue(_ track: Track) {
        if queue.isEmpty {
            play(track)
        } else {
            queue.append(track)
        }
    }

    func removeFromQueue(at offsets: IndexSet) {
        let currentId = currentTrack?.id
        queue.remove(atOffsets: offsets)
        if let currentId, let newIdx = queue.firstIndex(where: { $0.id == currentId }) {
            currentIndex = newIdx
        } else if queue.isEmpty {
            currentIndex = -1
            player.pause()
            isPlaying = false
        } else {
            currentIndex = min(currentIndex, queue.count - 1)
        }
    }

    func toggleShuffle() {
        isShuffled.toggle()
        guard isShuffled, let current = currentTrack else { return }
        var rest = queue.filter { $0.id != current.id }
        rest.shuffle()
        queue = [current] + rest
        currentIndex = 0
    }

    func cycleRepeat() {
        repeatMode = repeatMode.next
    }

    func togglePlayback() {
        guard currentTrack != nil else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            player.rate = settingsStore?.settings.playbackRate ?? 1.0
            isPlaying = true
        }
        updateNowPlayingInfo()
    }

    func applyPlaybackRate(_ rate: Float) {
        if isPlaying {
            player.rate = rate
        }
        updateNowPlayingInfo()
    }

    func seek(to fraction: Double) {
        let target = max(0, min(1, fraction)) * max(duration, 0)
        seekToSeconds(target)
    }

    func beginSeeking() {
        isSeeking = true
    }

    func updateSeekPreview(to seconds: TimeInterval) {
        currentTime = max(0, min(duration > 0 ? duration : seconds, seconds))
    }

    func seekToSeconds(_ seconds: TimeInterval) {
        let clamped = max(0, min(duration > 0 ? duration : seconds, seconds))
        isSeeking = true
        currentTime = clamped
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.isSeeking = false
                self?.updateNowPlayingElapsed()
            }
        }
    }

    func next() {
        guard !queue.isEmpty else { return }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            startCurrentTrack()
        } else if repeatMode == .all {
            currentIndex = 0
            startCurrentTrack()
        } else if settingsStore?.settings.autoplayRadio == true, let seed = currentTrack {
            Task {
                let existing = Set(queue.map(\.id))
                let related = await catalogService.fetchRelatedTracks(seed: seed, excluding: existing)
                if !related.isEmpty {
                    queue.append(contentsOf: related)
                    currentIndex += 1
                    startCurrentTrack()
                } else {
                    isPlaying = false
                }
            }
        } else {
            isPlaying = false
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seekToSeconds(0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
            startCurrentTrack()
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
            startCurrentTrack()
        } else {
            seekToSeconds(0)
        }
    }

    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        sleepTask = nil
        guard let minutes, minutes > 0 else {
            sleepTimerEnd = nil
            return
        }
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimerEnd = end
        sleepTask = Task {
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled else { return }
            player.pause()
            isPlaying = false
            sleepTimerEnd = nil
            updateNowPlayingInfo()
        }
    }

    private func startCurrentTrack() {
        guard let track = currentTrack else { return }
        playTask?.cancel()
        player.pause()
        isPlaying = false
        isResolving = true
        currentTime = 0
        duration = TimeInterval(track.duration)
        errorMessage = nil
        activeSourceLabel = ""
        library?.recordPlay(track)

        let useInnerTube = settingsStore?.settings.useInnerTube ?? true
        let rate = settingsStore?.settings.playbackRate ?? 1.0

        playTask = Task {
            var streamURL: URL?
            var resolvedDur: TimeInterval = TimeInterval(track.duration)
            var source = "Extrait Deezer"

            if useInnerTube {
                if let yt = await InnerTubeService.shared.resolveTrackAudio(track: track) {
                    streamURL = yt.url
                    if yt.duration > 0 { resolvedDur = yt.duration }
                    source = "InnerTube Audio"
                }
            }

            if streamURL == nil {
                streamURL = track.previewURL
                source = "Extrait Deezer"
            }

            guard !Task.isCancelled else { return }
            isResolving = false

            guard let finalURL = streamURL else {
                errorMessage = "Impossible de charger l'audio pour ce titre."
                return
            }

            activeSourceLabel = source
            duration = resolvedDur

            let asset = AVURLAsset(url: finalURL)
            if resolvedDur <= 0,
               let assetDur = try? await asset.load(.duration).seconds,
               assetDur.isFinite, assetDur > 1, assetDur < 36000 {
                duration = assetDur
            }
            guard !Task.isCancelled else { return }

            let item = AVPlayerItem(asset: asset)
            if let endObserver {
                NotificationCenter.default.removeObserver(endObserver)
            }
            if let failObserver {
                NotificationCenter.default.removeObserver(failObserver)
            }
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.repeatMode == .one {
                        self.seekToSeconds(0)
                        self.player.play()
                        self.player.rate = self.settingsStore?.settings.playbackRate ?? 1.0
                    } else {
                        self.next()
                    }
                }
            }
            failObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.next()
                }
            }

            player.replaceCurrentItem(with: item)
            player.play()
            player.rate = rate
            isPlaying = true
            updateNowPlayingInfo()
        }
    }

    private func setupRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let ev = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seekToSeconds(ev.positionTime) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? (settingsStore?.settings.playbackRate ?? 1.0) : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        if let artURL = track.artworkURL {
            Task { @MainActor in
                if let (data, _) = try? await URLSession.shared.data(from: artURL),
                   let image = UIImage(data: data) {
                    let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                    var updated = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                    updated[MPMediaItemPropertyArtwork] = artwork
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = updated
                }
            }
        }
    }

    private func updateNowPlayingElapsed() {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPMediaItemPropertyPlaybackDuration] = duration
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

// MARK: - Local Wi-Fi Desktop Remote Controller

struct DiscoveredPC: Identifiable, Hashable {
    var id: String { ip }
    let host: String
    let ip: String
    let port: Int
}

struct RemoteDesktopState {
    let host: String
    let title: String
    let artist: String
    let artworkURL: URL?
    let isPlaying: Bool
    let isLiked: Bool
    let currentTime: TimeInterval
    let duration: TimeInterval
    let volume: Double
    let isMuted: Bool
}

@MainActor
final class DesktopRemoteController: ObservableObject {
    @Published private(set) var discoveredPCs: [DiscoveredPC] = []
    @Published private(set) var connectedPC: DiscoveredPC?
    @Published private(set) var remoteState: RemoteDesktopState?
    @Published var errorMessage: String?

    private var listener: NWListener?
    private var pollTask: Task<Void, Never>?

    func startDiscovery() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.udp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: 47833)!)
            l.newConnectionHandler = { [weak self] conn in
                conn.start(queue: .global(qos: .utility))
                conn.receiveMessage { data, _, _, _ in
                    defer { conn.cancel() }
                    guard let data,
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          json["app"] as? String == "InterMusic",
                          let host = json["host"] as? String,
                          let port = json["port"] as? Int else { return }
                    let ip: String
                    if case let .hostPort(h, _) = conn.endpoint {
                        ip = "\(h)".replacingOccurrences(of: "%.*", with: "", options: .regularExpression)
                    } else {
                        return
                    }
                    let pc = DiscoveredPC(host: host, ip: ip, port: port)
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if !self.discoveredPCs.contains(where: { $0.ip == pc.ip }) {
                            self.discoveredPCs.append(pc)
                        }
                    }
                }
            }
            l.start(queue: .global(qos: .utility))
            listener = l
        } catch {}
    }

    func connect(to pc: DiscoveredPC) {
        connectedPC = pc
        errorMessage = nil
        startPolling()
    }

    func connectManual(ip: String) {
        let cleaned = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        connect(to: DiscoveredPC(host: cleaned, ip: cleaned, port: 47832))
    }

    func disconnect() {
        pollTask?.cancel()
        pollTask = nil
        connectedPC = nil
        remoteState = nil
    }

    func sendAction(_ action: String, value: Double? = nil) {
        guard let pc = connectedPC,
              let url = URL(string: "http://\(pc.ip):\(pc.port)/api/remote/action") else { return }
        Task {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 3
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String: Any] = ["action": action]
            if let value { body["value"] = value }
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            _ = try? await URLSession.shared.data(for: req)
            await fetchStateOnce()
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled && connectedPC != nil {
                await fetchStateOnce()
                try? await Task.sleep(for: .milliseconds(1500))
            }
        }
    }

    private func fetchStateOnce() async {
        guard let pc = connectedPC,
              let url = URL(string: "http://\(pc.ip):\(pc.port)/api/remote/state") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return
            }
            let host = json["host"] as? String ?? pc.host
            let state = json["state"] as? [String: Any]
            let track = state?["track"] as? [String: Any]
            let title = track?["name"] as? String ?? "Aucune lecture sur le PC"
            let artist = track?["artist"] as? String ?? host
            let imgStr = track?["imgUrl"] as? String ?? ""
            let isPlaying = (state?["playing"] as? Bool) ?? false
            let isLiked = (state?["liked"] as? Bool) ?? false
            let time = (state?["time"] as? Double) ?? Double(state?["time"] as? Int ?? 0)
            let dur = (state?["duration"] as? Double) ?? Double(state?["duration"] as? Int ?? 0)
            let vol = (state?["volume"] as? Double) ?? Double(state?["volume"] as? Int ?? 100)
            let muted = (state?["muted"] as? Bool) ?? false
            remoteState = RemoteDesktopState(
                host: host,
                title: title,
                artist: artist,
                artworkURL: URL(string: imgStr),
                isPlaying: isPlaying,
                isLiked: isLiked,
                currentTime: time,
                duration: dur,
                volume: vol,
                isMuted: muted
            )
            errorMessage = nil
        } catch {
            errorMessage = "Impossible de joindre \(pc.host) (\(pc.ip))."
        }
    }
}
