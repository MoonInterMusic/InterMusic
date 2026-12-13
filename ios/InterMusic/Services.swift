import AVFoundation
import Combine
import Foundation

enum CatalogError: LocalizedError {
    case invalidResponse

    var errorDescription: String? {
        "Le catalogue est momentanément indisponible."
    }
}

struct CatalogService {
    private let baseURL = URL(string: "https://api.deezer.com/")!

    func tracks(path: String) async throws -> [Track] {
        try await fetch(path: path, as: CatalogResponse<CatalogTrack>.self)
            .data.map(\.track)
    }

    func albums(path: String) async throws -> [Album] {
        try await fetch(path: path, as: CatalogResponse<CatalogAlbum>.self)
            .data.map(\.album)
    }

    func artists(path: String) async throws -> [Artist] {
        try await fetch(path: path, as: CatalogResponse<CatalogArtist>.self)
            .data.map(\.artist)
    }

    private func fetch<Response: Decodable>(
        path: String,
        as type: Response.Type
    ) async throws -> Response {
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
    @Published private(set) var searchResults: [Track] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let service = CatalogService()
    private var searchTask: Task<Void, Never>?

    func loadHome() async {
        guard tracks.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        async let fetchedTracks = try? service.tracks(path: "chart/0/tracks?limit=20")
        async let fetchedAlbums = try? service.albums(path: "chart/0/albums?limit=12")
        async let fetchedArtists = try? service.artists(path: "chart/0/artists?limit=12")

        let (newTracks, newAlbums, newArtists) = await (
            fetchedTracks, fetchedAlbums, fetchedArtists
        )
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
            searchResults = []
            return
        }

        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do {
                let allowed = CharacterSet.urlQueryAllowed.subtracting(
                    CharacterSet(charactersIn: "&=+#")
                )
                let encoded = term.addingPercentEncoding(withAllowedCharacters: allowed) ?? term
                let results = try await service.tracks(path: "search/track?q=\(encoded)&limit=25")
                guard !Task.isCancelled else { return }
                searchResults = results
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    func tracksForAlbum(_ album: Album) async throws -> [Track] {
        try await service.tracks(path: "album/\(album.id)/tracks?limit=50")
    }

    func dismissError() {
        errorMessage = nil
    }
}

@MainActor
final class MusicLibrary: ObservableObject {
    @Published private(set) var favorites: [Track] = []
    private let storageKey = "intermusic.ios.favorites"

    init() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let saved = try? JSONDecoder().decode([Track].self, from: data) else {
            return
        }
        favorites = saved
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
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

@MainActor
final class MusicPlayer: ObservableObject {
    @Published private(set) var currentTrack: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published var errorMessage: String?

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            self.currentTime = time.seconds.isFinite ? time.seconds : 0
            if let itemDuration = self.player.currentItem?.duration.seconds,
               itemDuration.isFinite, itemDuration > 0 {
                self.duration = itemDuration
            }
        }
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }

    func play(_ track: Track) {
        guard let previewURL = track.previewURL else {
            errorMessage = "Aucun aperçu audio n’est disponible pour ce titre."
            return
        }
        currentTrack = track
        currentTime = 0
        duration = TimeInterval(track.duration)
        errorMessage = nil
        let item = AVPlayerItem(url: previewURL)
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isPlaying = false
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        isPlaying = true
    }

    func togglePlayback() {
        guard currentTrack != nil else { return }
        if isPlaying {
            player.pause()
        } else {
            player.play()
        }
        isPlaying.toggle()
    }

    func seek(to fraction: Double) {
        let target = max(0, min(1, fraction)) * max(duration, 0)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        currentTime = target
    }
}
