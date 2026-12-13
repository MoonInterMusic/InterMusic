import Foundation

struct Track: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let artworkURL: URL?
    let previewURL: URL?
    let duration: Int

    var durationText: String {
        "\(duration / 60):\(String(format: "%02d", duration % 60))"
    }
}

struct Album: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artist: String
    let artworkURL: URL?
}

struct Artist: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let artworkURL: URL?
}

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
            album: album?.title ?? "",
            artworkURL: URL(string: album?.coverBig ?? album?.coverMedium ?? ""),
            previewURL: URL(string: preview ?? ""),
            duration: duration ?? 0
        )
    }
}

struct CatalogAlbum: Decodable {
    let id: Int
    let title: String
    let coverBig: String?
    let coverMedium: String?
    let artist: CatalogArtist?

    enum CodingKeys: String, CodingKey {
        case id, title, artist
        case coverBig = "cover_big"
        case coverMedium = "cover_medium"
    }

    var album: Album {
        Album(
            id: String(id),
            title: title,
            artist: artist?.name ?? "Artiste inconnu",
            artworkURL: URL(string: coverBig ?? coverMedium ?? "")
        )
    }
}

struct CatalogArtist: Decodable {
    let id: Int
    let name: String
    let pictureBig: String?
    let pictureMedium: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case pictureBig = "picture_big"
        case pictureMedium = "picture_medium"
    }

    var artist: Artist {
        Artist(
            id: String(id),
            name: name,
            artworkURL: URL(string: pictureBig ?? pictureMedium ?? "")
        )
    }
}
