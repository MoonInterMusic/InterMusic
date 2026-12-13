import SwiftUI

private enum Palette {
    static let background = Color(red: 0.047, green: 0.047, blue: 0.055)
    static let surface = Color(red: 0.092, green: 0.092, blue: 0.105)
    static let muted = Color(red: 0.62, green: 0.60, blue: 0.57)
    static let accent = Color(red: 0.88, green: 0.31, blue: 0.20)
    static let cream = Color(red: 0.96, green: 0.94, blue: 0.90)
}

private enum AppTab: String, CaseIterable {
    case discover = "Écouter"
    case search = "Recherche"
    case library = "Ma liste"

    var symbol: String {
        switch self {
        case .discover: return "house"
        case .search: return "magnifyingglass"
        case .library: return "heart"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var catalog: CatalogViewModel
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: MusicPlayer
    @State private var selectedTab: AppTab = .discover
    @State private var searchText = ""
    @State private var showingPlayer = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch selectedTab {
                case .discover:
                    discoverView
                case .search:
                    searchView
                case .library:
                    libraryView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if player.currentTrack != nil {
                MiniPlayer {
                    showingPlayer = true
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            tabBar
        }
        .background(Palette.background.ignoresSafeArea())
        .sheet(isPresented: $showingPlayer) {
            NowPlayingView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .alert("InterMusic", isPresented: Binding(
            get: { player.errorMessage != nil || catalog.errorMessage != nil },
            set: {
                if !$0 {
                    player.errorMessage = nil
                    catalog.dismissError()
                }
            }
        )) {
            Button("OK", role: .cancel) {
                player.errorMessage = nil
                catalog.dismissError()
            }
        } message: {
            Text(player.errorMessage ?? catalog.errorMessage ?? "")
        }
    }

    private var discoverView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 30) {
                masthead
                greeting

                if let featured = catalog.albums.first {
                    FeaturedCard(album: featured) {
                        playAlbum(featured)
                    }
                } else if catalog.isLoading {
                    FeaturedPlaceholder()
                }

                if !catalog.albums.isEmpty {
                    albumSection
                }
                if !catalog.artists.isEmpty {
                    artistSection
                }
                trackSection(title: "Les morceaux du moment", tracks: catalog.tracks)
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
    }

    private var masthead: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(Palette.accent)
                .frame(width: 9, height: 9)
            Text("INTERMUSIC")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .tracking(2.2)
                .foregroundStyle(Palette.cream)
            Spacer()
            Text("ÉCOUTE LIBRE")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .tracking(1.1)
                .foregroundStyle(Palette.muted)
        }
        .padding(.bottom, 12)
    }

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased())
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.5)
                .foregroundStyle(Palette.muted)
            HStack(spacing: 0) {
                Text("La musique, ")
                    .foregroundStyle(Palette.cream)
                Text("à toi.")
                    .italic()
                    .foregroundStyle(Palette.accent)
            }
            .font(.system(size: 38, weight: .regular, design: .serif))
            Text("De beaux morceaux, sans bruit autour.")
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
        }
    }

    private var albumSection: some View {
        VStack(alignment: .leading, spacing: 15) {
            SectionHeading(eyebrow: "À découvrir", title: "Albums choisis")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(catalog.albums) { album in
                        Button {
                            playAlbum(album)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ArtworkView(url: album.artworkURL)
                                    .frame(width: 142, height: 142)
                                Text(album.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Palette.cream)
                                    .lineLimit(1)
                                Text(album.artist)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Palette.muted)
                                    .lineLimit(1)
                            }
                            .frame(width: 142, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var artistSection: some View {
        VStack(alignment: .leading, spacing: 15) {
            SectionHeading(eyebrow: "En ce moment", title: "Des voix à suivre")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(catalog.artists) { artist in
                        VStack(spacing: 9) {
                            ArtworkView(url: artist.artworkURL, circular: true)
                                .frame(width: 76, height: 76)
                            Text(artist.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Palette.cream)
                                .lineLimit(1)
                        }
                        .frame(width: 82)
                    }
                }
            }
        }
    }

    private func trackSection(title: String, tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            SectionHeading(eyebrow: "La sélection", title: title)
            if tracks.isEmpty && catalog.isLoading {
                ProgressView().tint(Palette.accent).frame(maxWidth: .infinity).padding(24)
            } else {
                VStack(spacing: 4) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(
                            track: track,
                            number: index + 1,
                            isCurrent: player.currentTrack?.id == track.id,
                            isPlaying: player.isPlaying,
                            isFavorite: library.contains(track),
                            onPlay: { player.play(track) },
                            onFavorite: { library.toggleFavorite(track) }
                        )
                    }
                }
            }
        }
    }

    private var searchView: some View {
        VStack(alignment: .leading, spacing: 22) {
            pageHeading(eyebrow: "Ton prochain morceau", title: "Recherche")
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Palette.muted)
                TextField("Titre, artiste…", text: $searchText)
                    .font(.system(size: 16))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of: searchText) { _, value in catalog.search(value) }
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        catalog.search("")
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.muted)
                    }
                }
            }
            .padding(15)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14))

            if searchText.isEmpty {
                ContentUnavailableView(
                    "Un morceau en tête ?",
                    systemImage: "waveform",
                    description: Text("Recherche un titre ou un artiste.")
                )
                .foregroundStyle(Palette.muted)
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(Array(catalog.searchResults.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                number: index + 1,
                                isCurrent: player.currentTrack?.id == track.id,
                                isPlaying: player.isPlaying,
                                isFavorite: library.contains(track),
                                onPlay: { player.play(track) },
                                onFavorite: { library.toggleFavorite(track) }
                            )
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 28)
    }

    private var libraryView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                pageHeading(eyebrow: "Gardés pour plus tard", title: "Ma liste")
                Text("\(library.favorites.count) morceau\(library.favorites.count == 1 ? "" : "x")")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)

                if library.favorites.isEmpty {
                    ContentUnavailableView(
                        "Ta collection commence ici",
                        systemImage: "heart",
                        description: Text("Ajoute un morceau avec le cœur pour le retrouver ici.")
                    )
                    .foregroundStyle(Palette.muted)
                    .padding(.top, 48)
                } else {
                    VStack(spacing: 4) {
                        ForEach(Array(library.favorites.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                number: index + 1,
                                isCurrent: player.currentTrack?.id == track.id,
                                isPlaying: player.isPlaying,
                                isFavorite: true,
                                onPlay: { player.play(track) },
                                onFavorite: { library.toggleFavorite(track) }
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button {
                    selectedTab = tab
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 18, weight: selectedTab == tab ? .semibold : .regular))
                        Text(tab.rawValue)
                            .font(.system(size: 10, weight: selectedTab == tab ? .semibold : .regular))
                    }
                    .foregroundStyle(selectedTab == tab ? Palette.cream : Palette.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Palette.background)
        .overlay(alignment: .top) {
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
        }
    }

    private func pageHeading(eyebrow: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow.uppercased())
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.4)
                .foregroundStyle(Palette.muted)
            Text(title)
                .font(.system(size: 34, weight: .regular, design: .serif))
                .foregroundStyle(Palette.cream)
        }
        .padding(.top, 16)
    }

    private func playAlbum(_ album: Album) {
        Task {
            do {
                let albumTracks = try await catalog.tracksForAlbum(album)
                guard let firstTrack = albumTracks.first else {
                    player.errorMessage = "Aucun morceau disponible pour cet album."
                    return
                }
                player.play(firstTrack)
            } catch {
                player.errorMessage = error.localizedDescription
            }
        }
    }
}

private struct SectionHeading: View {
    let eyebrow: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(eyebrow.uppercased())
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .tracking(1.5)
                .foregroundStyle(Palette.accent)
            Text(title)
                .font(.system(size: 24, weight: .regular, design: .serif))
                .foregroundStyle(Palette.cream)
        }
    }
}

private struct FeaturedCard: View {
    let album: Album
    let onPlay: () -> Void

    var body: some View {
        Button(action: onPlay) {
            ZStack(alignment: .bottomLeading) {
                ArtworkView(url: album.artworkURL)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.82)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 6) {
                    Text("À LA UNE")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.8)
                        .foregroundStyle(.white.opacity(0.78))
                    Text(album.title)
                        .font(.system(size: 27, weight: .regular, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(album.artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.78))
                }
                .padding(20)
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Palette.accent, in: Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(18)
            }
            .frame(height: 245)
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }
}

private struct FeaturedPlaceholder: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(Palette.surface)
            .frame(height: 245)
            .overlay {
                ProgressView().tint(Palette.accent)
            }
    }
}

private struct ArtworkView: View {
    let url: URL?
    var circular = false

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                LinearGradient(
                    colors: [Palette.accent.opacity(0.65), Color(red: 0.19, green: 0.14, blue: 0.15)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "waveform")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .clipShape(circular ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 12)))
    }
}

private struct TrackRow: View {
    let track: Track
    let number: Int
    let isCurrent: Bool
    let isPlaying: Bool
    let isFavorite: Bool
    let onPlay: () -> Void
    let onFavorite: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                ZStack {
                    ArtworkView(url: track.artworkURL)
                    if isCurrent && isPlaying {
                        Image(systemName: "waveform")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.8), radius: 5)
                    }
                }
                .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)

            Button(action: onPlay) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isCurrent ? Palette.accent : Palette.cream)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 15))
                    .foregroundStyle(isFavorite ? Palette.accent : Palette.muted)
                    .frame(width: 32, height: 42)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 5)
    }
}

private struct MiniPlayer: View {
    @EnvironmentObject private var player: MusicPlayer
    let onOpen: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            Button(action: onOpen) {
                HStack(spacing: 11) {
                    ArtworkView(url: player.currentTrack?.artworkURL)
                        .frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.currentTrack?.title ?? "")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.cream)
                            .lineLimit(1)
                        Text(player.currentTrack?.artist ?? "")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: player.togglePlayback) {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.cream)
                    .frame(width: 38, height: 42)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .bottomLeading) {
            GeometryReader { proxy in
                Capsule()
                    .fill(Palette.accent)
                    .frame(width: proxy.size.width * progress, height: 2)
            }
            .frame(height: 2)
            .padding(.horizontal, 12)
        }
    }

    private var progress: CGFloat {
        guard player.duration > 0 else { return 0 }
        return CGFloat(min(1, player.currentTime / player.duration))
    }
}

private struct NowPlayingView: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.cream)
                        .frame(width: 42, height: 42)
                }
                Spacer()
                Text("EN COURS DE LECTURE")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .tracking(1.5)
                    .foregroundStyle(Palette.muted)
                Spacer()
                Image(systemName: "ellipsis")
                    .foregroundStyle(Palette.cream)
                    .frame(width: 42, height: 42)
            }
            .padding(.top, 16)

            Spacer(minLength: 20)
            ArtworkView(url: player.currentTrack?.artworkURL)
                .frame(maxWidth: 340)
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: Palette.accent.opacity(0.16), radius: 35, y: 15)
                .padding(.horizontal, 28)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(player.currentTrack?.title ?? "")
                        .font(.system(size: 23, weight: .regular, design: .serif))
                        .foregroundStyle(Palette.cream)
                        .lineLimit(1)
                    Text(player.currentTrack?.artist ?? "")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let track = player.currentTrack {
                    Button {
                        library.toggleFavorite(track)
                    } label: {
                        Image(systemName: library.contains(track) ? "heart.fill" : "heart")
                            .font(.system(size: 21))
                            .foregroundStyle(library.contains(track) ? Palette.accent : Palette.muted)
                    }
                }
            }
            .padding(.top, 28)

            Slider(
                value: Binding(
                    get: {
                        guard player.duration > 0 else { return 0 }
                        return player.currentTime / player.duration
                    },
                    set: { player.seek(to: $0) }
                ),
                in: 0...1
            )
            .tint(Palette.accent)
            .padding(.top, 22)

            HStack {
                Text(timeString(player.currentTime))
                Spacer()
                Text("Aperçu")
            }
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(Palette.muted)

            HStack(spacing: 48) {
                Image(systemName: "shuffle")
                    .font(.system(size: 18))
                    .foregroundStyle(Palette.muted)
                Button(action: player.togglePlayback) {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(Palette.accent, in: Circle())
                }
                Image(systemName: "repeat")
                    .font(.system(size: 18))
                    .foregroundStyle(Palette.muted)
            }
            .padding(.top, 28)
            Spacer(minLength: 30)
        }
        .padding(.horizontal, 28)
        .background(Palette.background.ignoresSafeArea())
    }

    private func timeString(_ seconds: TimeInterval) -> String {
        let value = max(0, Int(seconds))
        return "\(value / 60):\(String(format: "%02d", value % 60))"
    }
}
