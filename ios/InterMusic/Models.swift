import Foundation
import SwiftUI

struct Track: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artist: String
    let artistId: String
    let album: String
    let artworkURL: URL?
    let previewURL: URL?
    let duration: Int

    init(
        id: String,
        title: String,
        artist: String,
        artistId: String = "",
        album: String = "",
        artworkURL: URL? = nil,
        previewURL: URL? = nil,
        duration: Int = 0
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artistId = artistId
        self.album = album
        self.artworkURL = artworkURL
        self.previewURL = previewURL
        self.duration = duration
    }

    var durationText: String {
        Self.formatTime(TimeInterval(duration))
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.isFinite ? seconds : 0))
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }
}

struct Album: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artist: String
    let artworkURL: URL?
    let year: String

    init(id: String, title: String, artist: String, artworkURL: URL? = nil, year: String = "") {
        self.id = id
        self.title = title
        self.artist = artist
        self.artworkURL = artworkURL
        self.year = year
    }
}

struct Artist: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let artworkURL: URL?
}

struct Genre: Identifiable, Hashable {
    let id: Int
    let name: String
    let hexColor: String

    var color: Color { Color(hex: hexColor) }

    static let all: [Genre] = [
        Genre(id: 132, name: "Pop", hexColor: "#ff2d55"),
        Genre(id: 116, name: "Hip-Hop", hexColor: "#a855f7"),
        Genre(id: 165, name: "R&B / Soul", hexColor: "#3b82f6"),
        Genre(id: 106, name: "Électro", hexColor: "#14b8a6"),
        Genre(id: 152, name: "Rock", hexColor: "#f97316"),
        Genre(id: 85,  name: "Alternative", hexColor: "#22c55e"),
        Genre(id: 113, name: "Dance", hexColor: "#ec4899"),
        Genre(id: 84,  name: "Country", hexColor: "#ca8a04"),
        Genre(id: 197, name: "Latin", hexColor: "#ef4444"),
        Genre(id: 464, name: "Metal", hexColor: "#64748b"),
        Genre(id: 129, name: "Jazz", hexColor: "#eab308"),
        Genre(id: 7,   name: "Blues", hexColor: "#0ea5e9"),
    ]
}

struct UserPlaylist: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var source: String
    var artworkURL: URL?
    var tracks: [Track]
}

struct LrcLine: Identifiable, Hashable {
    let id: Int
    let time: TimeInterval
    let text: String
}

struct TrackLyrics: Hashable {
    let syncedLines: [LrcLine]
    let plain: String
    let instrumental: Bool
}

enum RepeatMode: String, Codable, CaseIterable {
    case off
    case all
    case one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var iconName: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

struct AccentOption: Identifiable, Hashable {
    let id: String
    let name: String
    let hex: String

    static let presets: [AccentOption] = [
        AccentOption(id: "vermillon", name: "Vermillon", hex: "#e04f33"),
        AccentOption(id: "ambre", name: "Ambre", hex: "#d97706"),
        AccentOption(id: "sauge", name: "Sauge", hex: "#16a34a"),
        AccentOption(id: "cobalt", name: "Cobalt", hex: "#2563eb"),
        AccentOption(id: "pourpre", name: "Pourpre", hex: "#c026d3"),
    ]
}

struct EqPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let values: [Double]

    static let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    static let all: [EqPreset] = [
        EqPreset(id: "flat", name: "Plat", values: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EqPreset(id: "bass", name: "Bass Boost", values: [7, 6, 4, 2, 0, 0, 0, 0, 0, 0]),
        EqPreset(id: "rap", name: "Rap", values: [5, 5, 3, 1, -1, -1, 1, 1, 2, 2]),
        EqPreset(id: "phonk", name: "Phonk", values: [8, 7, 3, 0, -2, -1, 1, 3, 4, 4]),
        EqPreset(id: "pop", name: "Pop", values: [-1, 0, 2, 3, 4, 3, 2, 1, 0, -1]),
        EqPreset(id: "rock", name: "Rock", values: [5, 4, 2, -1, -2, -1, 2, 3, 4, 4]),
        EqPreset(id: "electro", name: "Électro", values: [6, 5, 1, 0, -2, 0, 1, 3, 4, 5]),
        EqPreset(id: "vocal", name: "Vocal", values: [-3, -2, -1, 1, 3, 4, 4, 3, 1, 0]),
        EqPreset(id: "acoustic", name: "Acoustique", values: [3, 3, 2, 1, 1, 1, 2, 3, 3, 2]),
        EqPreset(id: "treble", name: "Aigus", values: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
    ]
}

struct AppSettings: Codable {
    var accentHex: String = "#e04f33"
    var useInnerTube: Bool = true
    var autoplayRadio: Bool = true
    var playbackRate: Float = 1.0
    var eqEnabled: Bool = false
    var eqBands: [Double] = Array(repeating: 0, count: 10)
    var eqPreamp: Double = 0
}

// MARK: - Deezer API DTOs

struct CatalogResponse<Item: Decodable>: Decodable {
    let data: [Item]
}

struct CatalogTrack: Decodable {
    let id: Int
    let title: String
    let duration: Int?
    let preview: String?
    let artist: CatalogArtist?
    let album: CatalogAlbum?

    var track: Track {
        Track(
            id: String(id),
            title: title,
            artist: artist?.name ?? "Artiste inconnu",
            artistId: artist.map { String($0.id) } ?? "",
            album: album?.title ?? "",
            artworkURL: URL(string: album?.coverXl ?? album?.coverBig ?? album?.coverMedium ?? ""),
            previewURL: URL(string: preview ?? ""),
            duration: duration ?? 0
        )
    }
}

struct CatalogAlbum: Decodable {
    let id: Int
    let title: String
    let coverXl: String?
    let coverBig: String?
    let coverMedium: String?
    let releaseDate: String?
    let artist: CatalogArtist?

    enum CodingKeys: String, CodingKey {
        case id, title, artist
        case coverXl = "cover_xl"
        case coverBig = "cover_big"
        case coverMedium = "cover_medium"
        case releaseDate = "release_date"
    }

    var album: Album {
        Album(
            id: String(id),
            title: title,
            artist: artist?.name ?? "Artiste inconnu",
            artworkURL: URL(string: coverXl ?? coverBig ?? coverMedium ?? ""),
            year: releaseDate.map { String($0.prefix(4)) } ?? ""
        )
    }
}

struct CatalogArtist: Decodable {
    let id: Int
    let name: String
    let pictureXl: String?
    let pictureBig: String?
    let pictureMedium: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case pictureXl = "picture_xl"
        case pictureBig = "picture_big"
        case pictureMedium = "picture_medium"
    }

    var artist: Artist {
        Artist(
            id: String(id),
            name: name,
            artworkURL: URL(string: pictureXl ?? pictureBig ?? pictureMedium ?? "")
        )
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
