import SwiftUI

// MARK: - Liquid Glass & Ambient Backdrop Helpers

struct LiquidGlassCard: ViewModifier {
    var cornerRadius: CGFloat = 20
    var opacity: Double = 0.28

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(opacity),
                                Color.white.opacity(0.08),
                                Color.white.opacity(0.02),
                                Color.white.opacity(0.14)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 10)
    }
}

extension View {
    func liquidGlass(cornerRadius: CGFloat = 20, opacity: Double = 0.28) -> some View {
        modifier(LiquidGlassCard(cornerRadius: cornerRadius, opacity: opacity))
    }
}

struct AmbientArtworkBackdrop: View {
    let url: URL?
    let accent: Color

    var body: some View {
        ZStack {
            Color.black
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 65)
                        .saturation(1.6)
                        .scaleEffect(1.35)
                        .opacity(0.55)
                } else {
                    LinearGradient(
                        colors: [accent.opacity(0.45), Color.black],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            LinearGradient(
                colors: [
                    Color.black.opacity(0.25),
                    Color.black.opacity(0.55),
                    Color.black.opacity(0.88)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Root ContentView

struct ContentView: View {
    @EnvironmentObject private var catalog: CatalogViewModel
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var remote: DesktopRemoteController

    @State private var selectedTab = 0
    @State private var showNowPlaying = false
    @State private var playlistPickerTrack: Track?

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case 0:
                    HomeView(onPickPlaylist: { playlistPickerTrack = $0 })
                case 1:
                    SearchView(onPickPlaylist: { playlistPickerTrack = $0 })
                case 2:
                    LibraryView(onPickPlaylist: { playlistPickerTrack = $0 })
                case 3:
                    PCRemoteTabView()
                default:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 10) {
                if player.currentTrack != nil && selectedTab != 3 {
                    MiniPlayerBar(showNowPlaying: $showNowPlaying)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                LiquidGlassTabBar(
                    selectedTab: $selectedTab,
                    pcBadgeActive: remote.connectedPC != nil || !remote.discoveredPCs.isEmpty
                )
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .fullScreenCover(isPresented: $showNowPlaying) {
            NowPlayingSheet(onPickPlaylist: { playlistPickerTrack = $0 })
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(settings)
                .environmentObject(remote)
        }
        .sheet(item: $playlistPickerTrack) { track in
            PlaylistPickerSheet(track: track)
                .environmentObject(library)
                .environmentObject(settings)
        }
        .alert("Lecture", isPresented: Binding(
            get: { player.errorMessage != nil },
            set: { if !$0 { player.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { player.errorMessage = nil }
        } message: {
            Text(player.errorMessage ?? "")
        }
    }
}

// MARK: - Custom Floating Liquid Glass Bottom Bar (iOS Only)

struct LiquidGlassTabBar: View {
    @Binding var selectedTab: Int
    let pcBadgeActive: Bool
    @EnvironmentObject private var settings: SettingsStore
    @Namespace private var tabNS

    private let items: [(tag: Int, title: String, icon: String)] = [
        (0, "Accueil", "house.fill"),
        (1, "Recherche", "magnifyingglass"),
        (2, "Biblio", "rectangle.stack.fill"),
        (3, "PC", "desktopcomputer"),
        (4, "Réglages", "gearshape.fill")
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.tag) { item in
                let isSelected = selectedTab == item.tag
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        selectedTab = item.tag
                    }
                } label: {
                    VStack(spacing: 3) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: item.icon)
                                .font(.system(size: 18, weight: isSelected ? .bold : .medium))
                            if item.tag == 3 && pcBadgeActive {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 7, height: 7)
                                    .offset(x: 4, y: -2)
                            }
                        }
                        Text(item.title)
                            .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? .white : .white.opacity(0.62))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.24),
                                            Color.white.opacity(0.08)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(Color.white.opacity(0.38), lineWidth: 0.8)
                                )
                                .matchedGeometryEffect(id: "activeTabPill", in: tabNS)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.55),
                            Color(white: 0.82).opacity(0.22),
                            Color.white.opacity(0.08),
                            Color(white: 0.90).opacity(0.38)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
        )
        .shadow(color: .black.opacity(0.5), radius: 22, x: 0, y: 12)
    }
}

// MARK: - Home View (Hero + Genres + Albums + Artists + Top Tracks)

struct HomeView: View {
    @EnvironmentObject private var catalog: CatalogViewModel
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var settings: SettingsStore

    let onPickPlaylist: (Track) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    // Genres horizontal bar (Liquid Glass pills)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            GenrePill(
                                title: "Pour vous",
                                color: settings.accentColor,
                                isSelected: catalog.selectedGenre == nil
                            ) {
                                Task { await catalog.loadHome(genre: nil) }
                            }
                            ForEach(Genre.all) { genre in
                                GenrePill(
                                    title: genre.name,
                                    color: genre.color,
                                    isSelected: catalog.selectedGenre?.id == genre.id
                                ) {
                                    Task { await catalog.loadHome(genre: genre) }
                                }
                            }
                        }
                        .padding(.horizontal)
                    }

                    if catalog.isLoading && catalog.tracks.isEmpty {
                        ProgressView("Chargement...")
                            .frame(maxWidth: .infinity, minHeight: 240)
                    } else {
                        if let err = catalog.errorMessage {
                            VStack(spacing: 12) {
                                Text(err).foregroundStyle(.secondary)
                                Button("Réessayer") {
                                    Task { await catalog.loadHome(genre: catalog.selectedGenre) }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                        }

                        // Hero Featured Track Card
                        if let hero = catalog.tracks.first {
                            HeroTrackCard(track: hero, allTracks: catalog.tracks)
                                .padding(.horizontal)
                        }

                        if !catalog.albums.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(catalog.selectedGenre == nil ? "Albums du moment" : "Albums · \(catalog.selectedGenre!.name)")
                                    .font(.title2.bold())
                                    .padding(.horizontal)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 16) {
                                        ForEach(catalog.albums) { album in
                                            NavigationLink(value: album) {
                                                AlbumCard(album: album)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }

                        if !catalog.artists.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                Text("Artistes à découvrir")
                                    .font(.title2.bold())
                                    .padding(.horizontal)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 16) {
                                        ForEach(catalog.artists) { artist in
                                            NavigationLink(value: artist) {
                                                ArtistCard(artist: artist)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }

                        if !catalog.tracks.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text(catalog.selectedGenre == nil ? "Top titres" : "Titres · \(catalog.selectedGenre!.name)")
                                        .font(.title2.bold())
                                    Spacer()
                                    Button {
                                        if let first = catalog.tracks.first {
                                            player.play(first, in: catalog.tracks)
                                        }
                                    } label: {
                                        Label("Tout lire", systemImage: "play.fill")
                                            .font(.caption.bold())
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .liquidGlass(cornerRadius: 16)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal)

                                LazyVStack(spacing: 6) {
                                    ForEach(catalog.tracks) { track in
                                        TrackRow(
                                            track: track,
                                            allTracks: catalog.tracks,
                                            onPickPlaylist: onPickPlaylist
                                        )
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
                .padding(.vertical)
                .padding(.bottom, player.currentTrack != nil ? 96 : 20)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Écouter")
            .navigationDestination(for: Album.self) { album in
                AlbumDetailView(album: album, onPickPlaylist: onPickPlaylist)
            }
            .navigationDestination(for: Artist.self) { artist in
                ArtistProfileView(artist: artist, onPickPlaylist: onPickPlaylist)
            }
            .refreshable {
                await catalog.loadHome(genre: catalog.selectedGenre)
            }
        }
    }
}

struct HeroTrackCard: View {
    let track: Track
    let allTracks: [Track]
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: track.artworkURL) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [settings.accentColor.opacity(0.5), .black], startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(height: 210)
            .clipped()
            .overlay(
                LinearGradient(
                    colors: [.clear, .black.opacity(0.35), .black.opacity(0.85)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("EN VEDETTE")
                        .font(.caption2.weight(.heavy))
                        .tracking(1.2)
                        .foregroundStyle(settings.accentColor)
                    Text(track.title)
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    player.play(track, in: allTracks)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(settings.accentColor, in: Circle())
                        .shadow(color: settings.accentColor.opacity(0.5), radius: 12, y: 4)
                }
            }
            .padding(18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
        .onTapGesture {
            player.play(track, in: allTracks)
        }
    }
}

struct GenrePill: View {
    let title: String
    let color: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background {
                    if isSelected {
                        Capsule().fill(color.gradient)
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                    }
                }
                .overlay(
                    Capsule().stroke(Color.white.opacity(isSelected ? 0.35 : 0.14), lineWidth: 1)
                )
                .foregroundStyle(.white)
        }
    }
}

// MARK: - Search View

struct SearchView: View {
    @EnvironmentObject private var catalog: CatalogViewModel
    @EnvironmentObject private var player: MusicPlayer
    @State private var query = ""

    let onPickPlaylist: (Track) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Explorer par genre")
                                .font(.title2.bold())
                                .padding(.horizontal)

                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                                ForEach(Genre.all) { genre in
                                    NavigationLink {
                                        GenreTracksView(genre: genre, onPickPlaylist: onPickPlaylist)
                                    } label: {
                                        Text(genre.name)
                                            .font(.headline)
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity, minHeight: 74, alignment: .bottomLeading)
                                            .padding(14)
                                            .background(genre.color.gradient)
                                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    .stroke(Color.white.opacity(0.22), lineWidth: 1)
                                            )
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                    } else {
                        if !catalog.searchArtists.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Artistes").font(.title3.bold()).padding(.horizontal)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 16) {
                                        ForEach(catalog.searchArtists) { artist in
                                            NavigationLink(value: artist) {
                                                ArtistCard(artist: artist)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }

                        if !catalog.searchAlbums.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Albums").font(.title3.bold()).padding(.horizontal)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 16) {
                                        ForEach(catalog.searchAlbums) { album in
                                            NavigationLink(value: album) {
                                                AlbumCard(album: album)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }

                        if !catalog.searchTracks.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Titres").font(.title3.bold()).padding(.horizontal)
                                LazyVStack(spacing: 6) {
                                    ForEach(catalog.searchTracks) { track in
                                        TrackRow(
                                            track: track,
                                            allTracks: catalog.searchTracks,
                                            onPickPlaylist: onPickPlaylist
                                        )
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
                .padding(.vertical)
                .padding(.bottom, player.currentTrack != nil ? 96 : 20)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Recherche")
            .searchable(text: $query, prompt: "Titres, artistes, albums...")
            .onChange(of: query) { _, newValue in
                catalog.search(newValue)
            }
            .navigationDestination(for: Album.self) { album in
                AlbumDetailView(album: album, onPickPlaylist: onPickPlaylist)
            }
            .navigationDestination(for: Artist.self) { artist in
                ArtistProfileView(artist: artist, onPickPlaylist: onPickPlaylist)
            }
        }
    }
}

struct GenreTracksView: View {
    let genre: Genre
    let onPickPlaylist: (Track) -> Void

    @EnvironmentObject private var catalog: CatalogViewModel
    @EnvironmentObject private var player: MusicPlayer
    @State private var tracks: [Track] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            if isLoading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            } else {
                LazyVStack(spacing: 6) {
                    ForEach(tracks) { track in
                        TrackRow(track: track, allTracks: tracks, onPickPlaylist: onPickPlaylist)
                    }
                }
                .padding()
                .padding(.bottom, player.currentTrack != nil ? 96 : 20)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(genre.name)
        .task {
            tracks = (try? await catalog.service.tracks(path: "chart/\(genre.id)/tracks?limit=30")) ?? []
            isLoading = false
        }
    }
}

// MARK: - Library View

struct LibraryView: View {
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var settings: SettingsStore

    @State private var segment = 0
    @State private var showCreatePlaylist = false
    @State private var newPlaylistName = ""
    @State private var showImportSheet = false

    let onPickPlaylist: (Track) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $segment) {
                    Text("Favoris (\(library.favorites.count))").tag(0)
                    Text("Playlists (\(library.playlists.count))").tag(1)
                    Text("Historique").tag(2)
                }
                .pickerStyle(.segmented)
                .padding()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if segment == 0 {
                            if library.favorites.isEmpty {
                                ContentUnavailableView(
                                    "Aucun favori",
                                    systemImage: "heart",
                                    description: Text("Appuie sur le cœur d'un titre pour l'enregistrer ici.")
                                )
                                .padding(.top, 50)
                            } else {
                                HStack {
                                    Button {
                                        if let first = library.favorites.first {
                                            player.play(first, in: library.favorites)
                                        }
                                    } label: {
                                        Label("Tout lire", systemImage: "play.fill")
                                            .font(.subheadline.bold())
                                    }
                                    .buttonStyle(.borderedProminent)
                                    Spacer()
                                }
                                .padding(.horizontal)

                                LazyVStack(spacing: 6) {
                                    ForEach(library.favorites) { track in
                                        TrackRow(track: track, allTracks: library.favorites, onPickPlaylist: onPickPlaylist)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        } else if segment == 1 {
                            HStack(spacing: 12) {
                                Button { showCreatePlaylist = true } label: {
                                    Label("Créer", systemImage: "plus")
                                        .font(.subheadline.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(settings.accentColor.gradient, in: RoundedRectangle(cornerRadius: 14))
                                        .foregroundStyle(.white)
                                }

                                Button { showImportSheet = true } label: {
                                    Label("Importer", systemImage: "square.and.arrow.down")
                                        .font(.subheadline.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .liquidGlass(cornerRadius: 14)
                                        .foregroundStyle(.white)
                                }
                            }
                            .padding(.horizontal)

                            if library.playlists.isEmpty {
                                ContentUnavailableView(
                                    "Aucune playlist",
                                    systemImage: "music.note.list",
                                    description: Text("Crée une playlist ou importe un lien Spotify / Deezer.")
                                )
                                .padding(.top, 50)
                            } else {
                                LazyVStack(spacing: 10) {
                                    ForEach(library.playlists) { playlist in
                                        NavigationLink(value: playlist) {
                                            HStack(spacing: 14) {
                                                ArtworkView(url: playlist.artworkURL, size: 58, cornerRadius: 12)
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(playlist.name).font(.headline)
                                                    Text("\(playlist.tracks.count) titres · \(playlist.source)")
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                }
                                                Spacer()
                                                Image(systemName: "chevron.right")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(10)
                                            .liquidGlass(cornerRadius: 16, opacity: 0.16)
                                        }
                                        .buttonStyle(.plain)
                                        .contextMenu {
                                            Button(role: .destructive) {
                                                library.deletePlaylist(playlist)
                                            } label: {
                                                Label("Supprimer", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal)
                            }
                        } else {
                            if library.history.isEmpty {
                                ContentUnavailableView(
                                    "Historique vide",
                                    systemImage: "clock",
                                    description: Text("Les titres que tu écoutes apparaîtront ici.")
                                )
                                .padding(.top, 50)
                            } else {
                                HStack {
                                    Text("Écoutes récentes").font(.headline)
                                    Spacer()
                                    Button("Effacer", role: .destructive) {
                                        library.clearHistory()
                                    }
                                    .font(.caption)
                                }
                                .padding(.horizontal)

                                LazyVStack(spacing: 6) {
                                    ForEach(library.history) { track in
                                        TrackRow(track: track, allTracks: library.history, onPickPlaylist: onPickPlaylist)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                    .padding(.bottom, player.currentTrack != nil ? 96 : 20)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Bibliothèque")
            .navigationDestination(for: UserPlaylist.self) { pl in
                PlaylistDetailView(playlistId: pl.id, onPickPlaylist: onPickPlaylist)
            }
            .alert("Nouvelle playlist", isPresented: $showCreatePlaylist) {
                TextField("Nom de la playlist", text: $newPlaylistName)
                Button("Créer") {
                    library.createPlaylist(name: newPlaylistName)
                    newPlaylistName = ""
                }
                Button("Annuler", role: .cancel) { newPlaylistName = "" }
            }
            .sheet(isPresented: $showImportSheet) {
                ImportPlaylistSheet()
                    .environmentObject(library)
                    .environmentObject(settings)
            }
        }
    }
}

struct PlaylistDetailView: View {
    let playlistId: String
    let onPickPlaylist: (Track) -> Void

    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: MusicPlayer

    private var playlist: UserPlaylist? {
        library.playlists.first(where: { $0.id == playlistId })
    }

    var body: some View {
        ScrollView {
            if let playlist {
                VStack(spacing: 18) {
                    ArtworkView(url: playlist.artworkURL, size: 210, cornerRadius: 20)
                        .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                    VStack(spacing: 4) {
                        Text(playlist.name).font(.title2.bold())
                        Text("\(playlist.tracks.count) titres · \(playlist.source)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if !playlist.tracks.isEmpty {
                        Button {
                            player.play(playlist.tracks[0], in: playlist.tracks)
                        } label: {
                            Label("Lire", systemImage: "play.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.horizontal)

                        LazyVStack(spacing: 6) {
                            ForEach(playlist.tracks) { track in
                                TrackRow(track: track, allTracks: playlist.tracks, onPickPlaylist: onPickPlaylist)
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical)
                .padding(.bottom, player.currentTrack != nil ? 96 : 20)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ImportPlaylistSheet: View {
    @EnvironmentObject private var library: MusicLibrary
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var isImporting = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Lien Spotify ou Deezer") {
                    TextField("https://open.spotify.com/playlist/...", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }

                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }

                Section {
                    Button {
                        Task {
                            isImporting = true
                            errorText = nil
                            do {
                                let imported = try await PlaylistImporter.importFromURL(urlText)
                                library.addImportedPlaylist(imported)
                                dismiss()
                            } catch {
                                errorText = error.localizedDescription
                            }
                            isImporting = false
                        }
                    } label: {
                        if isImporting {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Text("Importer la playlist").frame(maxWidth: .infinity)
                        }
                    }
                    .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting)
                }
            }
            .navigationTitle("Importer")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}

struct PlaylistPickerSheet: View {
    let track: Track
    @EnvironmentObject private var library: MusicLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Créer et ajouter") {
                    HStack {
                        TextField("Nouvelle playlist...", text: $newName)
                        Button("Créer") {
                            let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !name.isEmpty else { return }
                            library.createPlaylist(name: name)
                            if let created = library.playlists.first {
                                library.addTrack(track, to: created.id)
                            }
                            dismiss()
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("Mes playlists") {
                    ForEach(library.playlists) { pl in
                        Button {
                            library.addTrack(track, to: pl.id)
                            dismiss()
                        } label: {
                            HStack {
                                Text(pl.name)
                                Spacer()
                                Text("\(pl.tracks.count)").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Ajouter à une playlist")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Album & Artist Detail Views

struct AlbumDetailView: View {
    let album: Album
    let onPickPlaylist: (Track) -> Void

    @EnvironmentObject private var catalog: CatalogViewModel
    @EnvironmentObject private var player: MusicPlayer
    @State private var tracks: [Track] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                ArtworkView(url: album.artworkURL, size: 220, cornerRadius: 20)
                    .shadow(color: .black.opacity(0.5), radius: 22, y: 12)
                VStack(spacing: 4) {
                    Text(album.title).font(.title2.bold()).multilineTextAlignment(.center)
                    Text(album.artist + (album.year.isEmpty ? "" : " · \(album.year)"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if !tracks.isEmpty {
                    Button {
                        player.play(tracks[0], in: tracks)
                    } label: {
                        Label("Lire l'album", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)
                }

                if isLoading {
                    ProgressView().padding()
                } else {
                    LazyVStack(spacing: 6) {
                        ForEach(tracks) { track in
                            TrackRow(track: track, allTracks: tracks, onPickPlaylist: onPickPlaylist)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
            .padding(.bottom, player.currentTrack != nil ? 96 : 20)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task {
            tracks = (try? await catalog.tracksForAlbum(album)) ?? []
            isLoading = false
        }
    }
}

struct ArtistProfileView: View {
    let artist: Artist
    let onPickPlaylist: (Track) -> Void

    @EnvironmentObject private var catalog: CatalogViewModel
    @EnvironmentObject private var player: MusicPlayer
    @State private var topTracks: [Track] = []
    @State private var albums: [Album] = []
    @State private var related: [Artist] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(spacing: 14) {
                    ArtworkView(url: artist.artworkURL, size: 164, cornerRadius: 82)
                        .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                    Text(artist.name).font(.title.bold())
                    if !topTracks.isEmpty {
                        Button {
                            player.play(topTracks[0], in: topTracks)
                        } label: {
                            Label("Lire les titres", systemImage: "play.fill")
                                .font(.subheadline.bold())
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity)

                if isLoading {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    if !topTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Titres populaires").font(.title3.bold()).padding(.horizontal)
                            LazyVStack(spacing: 6) {
                                ForEach(topTracks) { track in
                                    TrackRow(track: track, allTracks: topTracks, onPickPlaylist: onPickPlaylist)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    if !albums.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Discographie").font(.title3.bold()).padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 16) {
                                    ForEach(albums) { album in
                                        NavigationLink(value: album) {
                                            AlbumCard(album: album)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    if !related.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Artistes similaires").font(.title3.bold()).padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 16) {
                                    ForEach(related) { rel in
                                        NavigationLink(value: rel) {
                                            ArtistCard(artist: rel)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
            }
            .padding(.vertical)
            .padding(.bottom, player.currentTrack != nil ? 96 : 20)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let res = await catalog.artistDetails(artist)
            topTracks = res.tracks
            albums = res.albums
            related = res.related
            isLoading = false
        }
    }
}

// MARK: - Floating Liquid Glass Mini Player

struct MiniPlayerBar: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var settings: SettingsStore
    @Binding var showNowPlaying: Bool

    private var progress: Double {
        player.duration > 0 ? min(1, max(0, player.currentTime / player.duration)) : 0
    }

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ArtworkView(url: track.artworkURL, size: 44, cornerRadius: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(player.isResolving ? "Chargement InnerTube..." : track.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    Spacer()
                    if player.isResolving {
                        ProgressView().tint(.white)
                    } else {
                        Button {
                            player.togglePlayback()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                        }
                        Button {
                            player.next()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.title3)
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.12))
                        Rectangle()
                            .fill(settings.accentColor)
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 2.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .liquidGlass(cornerRadius: 20, opacity: 0.32)
            .onTapGesture { showNowPlaying = true }
        }
    }
}

// MARK: - Apple Music + Liquid Glass Now Playing & Integrated Lyrics

struct NowPlayingSheet: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var remote: DesktopRemoteController
    @Environment(\.dismiss) private var dismiss

    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showEq = false
    @State private var showRemote = false

    let onPickPlaylist: (Track) -> Void

    var body: some View {
        Group {
            if let track = player.currentTrack {
                VStack(spacing: 0) {
                    // Top Grabber & Header
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.down")
                                .font(.headline)
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 36, height: 36)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        Spacer()
                        if !player.activeSourceLabel.isEmpty {
                            Text(player.activeSourceLabel)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                        }
                        Spacer()
                        Menu {
                            Button { onPickPlaylist(track) } label: {
                                Label("Ajouter à une playlist", systemImage: "text.badge.plus")
                            }
                            Divider()
                            Button("Minuterie : Désactiver") { player.setSleepTimer(minutes: nil) }
                            Button("Minuterie : 15 min") { player.setSleepTimer(minutes: 15) }
                            Button("Minuterie : 30 min") { player.setSleepTimer(minutes: 30) }
                            Button("Minuterie : 45 min") { player.setSleepTimer(minutes: 45) }
                            Button("Minuterie : 60 min") { player.setSleepTimer(minutes: 60) }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.headline)
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 36, height: 36)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 12)

                    if showLyrics {
                        // Compact Header when Lyrics are visible (Apple Music style)
                        HStack(spacing: 12) {
                            ArtworkView(url: track.artworkURL, size: 52, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.7))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                library.toggleFavorite(track)
                            } label: {
                                Image(systemName: library.contains(track) ? "heart.fill" : "heart")
                                    .font(.title3)
                                    .foregroundStyle(library.contains(track) ? settings.accentColor : .white.opacity(0.75))
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 14)

                        AppleMusicLyricsView(track: track)
                            .padding(.vertical, 8)
                    } else {
                        Spacer(minLength: 10)

                        // Large Animated Artwork
                        ArtworkView(url: track.artworkURL, size: 310, cornerRadius: 24)
                            .scaleEffect(player.isPlaying ? 1.0 : 0.90)
                            .shadow(color: .black.opacity(0.55), radius: 28, y: 16)
                            .animation(.spring(response: 0.45, dampingFraction: 0.75), value: player.isPlaying)

                        Spacer(minLength: 16)

                        // Title + Artist + Heart
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(track.title)
                                    .font(.title2.bold())
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.title3)
                                    .foregroundStyle(.white.opacity(0.72))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                library.toggleFavorite(track)
                            } label: {
                                Image(systemName: library.contains(track) ? "heart.fill" : "heart")
                                    .font(.title2)
                                    .foregroundStyle(library.contains(track) ? settings.accentColor : .white.opacity(0.75))
                                    .frame(width: 44, height: 44)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                        }
                        .padding(.horizontal, 26)
                        .padding(.bottom, 16)
                    }

                    // Liquid Glass Interactive Scrubber
                    LiquidProgressBar()
                        .padding(.horizontal, 26)
                        .padding(.bottom, 18)

                    // Transport Controls
                    HStack(spacing: 30) {
                        Button { player.toggleShuffle() } label: {
                            Image(systemName: "shuffle")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(player.isShuffled ? settings.accentColor : .white.opacity(0.65))
                        }

                        Button { player.previous() } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(.white)
                        }

                        Button { player.togglePlayback() } label: {
                            ZStack {
                                Circle()
                                    .fill(.ultraThinMaterial)
                                    .frame(width: 72, height: 72)
                                    .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 1))
                                if player.isResolving {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 30))
                                        .foregroundStyle(.white)
                                        .offset(x: player.isPlaying ? 0 : 2)
                                }
                            }
                        }

                        Button { player.next() } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(.white)
                        }

                        Button { player.cycleRepeat() } label: {
                            Image(systemName: player.repeatMode.iconName)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(player.repeatMode != .off ? settings.accentColor : .white.opacity(0.65))
                        }
                    }
                    .padding(.bottom, 22)

                    // Bottom Liquid Glass Action Pill
                    HStack(spacing: 28) {
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                showLyrics.toggle()
                            }
                        } label: {
                            Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                                .font(.title3)
                                .foregroundStyle(showLyrics ? settings.accentColor : .white.opacity(0.75))
                        }

                        Button { showEq = true } label: {
                            Image(systemName: "slider.vertical.3")
                                .font(.title3)
                                .foregroundStyle(settings.settings.eqEnabled ? settings.accentColor : .white.opacity(0.75))
                        }

                        Button { showQueue = true } label: {
                            Image(systemName: "list.bullet")
                                .font(.title3)
                                .foregroundStyle(.white.opacity(0.75))
                        }

                        Button { showRemote = true } label: {
                            Image(systemName: remote.connectedPC != nil || !remote.discoveredPCs.isEmpty ? "desktopcomputer.and.arrow.down" : "desktopcomputer")
                                .font(.title3)
                                .foregroundStyle(remote.connectedPC != nil ? settings.accentColor : .white.opacity(0.75))
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .liquidGlass(cornerRadius: 24, opacity: 0.25)
                    .padding(.bottom, 20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background {
            AmbientArtworkBackdrop(
                url: player.currentTrack?.artworkURL,
                accent: settings.accentColor
            )
        }
        .sheet(isPresented: $showQueue) {
            QueueSheet()
                .environmentObject(player)
                .environmentObject(settings)
        }
        .sheet(isPresented: $showEq) {
            EqualizerSheet()
                .environmentObject(settings)
        }
        .sheet(isPresented: $showRemote) {
            RemoteControlSheet()
                .environmentObject(remote)
                .environmentObject(settings)
        }
    }
}

struct LiquidProgressBar: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var settings: SettingsStore
    @State private var isDragging = false
    @State private var dragFraction: Double = 0

    private var currentFraction: Double {
        if isDragging { return dragFraction }
        return player.duration > 0 ? min(1, max(0, player.currentTime / player.duration)) : 0
    }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.2))
                        .frame(height: isDragging ? 9 : 6)
                    Capsule()
                        .fill(Color.white)
                        .frame(width: max(0, geo.size.width * currentFraction), height: isDragging ? 9 : 6)
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isDragging {
                                isDragging = true
                                player.beginSeeking()
                            }
                            let frac = min(1, max(0, value.location.x / max(1, geo.size.width)))
                            dragFraction = frac
                            player.updateSeekPreview(to: frac * player.duration)
                        }
                        .onEnded { value in
                            let frac = min(1, max(0, value.location.x / max(1, geo.size.width)))
                            isDragging = false
                            player.seekToSeconds(frac * player.duration)
                        }
                )
            }
            .frame(height: 24)
            .animation(.easeOut(duration: 0.15), value: isDragging)

            HStack {
                Text(Track.formatTime(isDragging ? dragFraction * player.duration : player.currentTime))
                Spacer()
                Text("-\(Track.formatTime(max(0, player.duration - (isDragging ? dragFraction * player.duration : player.currentTime))))")
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(.white.opacity(0.65))
        }
    }
}

// MARK: - Apple Music Style Synced Lyrics View

struct AppleMusicLyricsView: View {
    let track: Track
    @EnvironmentObject private var player: MusicPlayer
    @State private var lyrics: TrackLyrics?
    @State private var isLoading = true

    private func activeLineId(in lines: [LrcLine]) -> Int? {
        var active: Int?
        for line in lines {
            if line.time <= player.currentTime + 0.25 {
                active = line.id
            } else {
                break
            }
        }
        return active
    }

    var body: some View {
        Group {
            if isLoading {
                VStack {
                    Spacer()
                    ProgressView().tint(.white)
                    Text("Chargement des paroles...")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.top, 8)
                    Spacer()
                }
            } else if let lyrics {
                if lyrics.instrumental {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: "music.quarternote.3")
                            .font(.system(size: 44))
                            .foregroundStyle(.white.opacity(0.6))
                        Text("Instrumental")
                            .font(.title3.bold())
                            .foregroundStyle(.white.opacity(0.8))
                        Spacer()
                    }
                } else if !lyrics.syncedLines.isEmpty {
                    let activeId = activeLineId(in: lyrics.syncedLines)
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 22) {
                                Color.clear.frame(height: 40)
                                ForEach(lyrics.syncedLines) { line in
                                    let isActive = line.id == activeId
                                    let isPast = (activeId != nil && line.id < activeId!)
                                    Text(line.text.isEmpty ? "•••" : line.text)
                                        .font(.system(size: isActive ? 27 : 23, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                        .opacity(isActive ? 1.0 : (isPast ? 0.28 : 0.42))
                                        .blur(radius: isActive ? 0 : 1.0)
                                        .scaleEffect(isActive ? 1.02 : 0.98, anchor: .leading)
                                        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: isActive)
                                        .id(line.id)
                                        .onTapGesture {
                                            player.seekToSeconds(line.time)
                                        }
                                }
                                Color.clear.frame(height: 120)
                            }
                            .padding(.horizontal, 26)
                        }
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .black, location: 0.12),
                                    .init(color: .black, location: 0.85),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .onChange(of: activeId) { _, newId in
                            if let newId {
                                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                                    proxy.scrollTo(newId, anchor: .center)
                                }
                            }
                        }
                    }
                } else if !lyrics.plain.isEmpty {
                    ScrollView(showsIndicators: false) {
                        Text(lyrics.plain)
                            .font(.system(size: 21, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineSpacing(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(26)
                    }
                } else {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "quote.bubble")
                            .font(.system(size: 40))
                            .foregroundStyle(.white.opacity(0.5))
                        Text("Paroles indisponibles")
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.7))
                        Spacer()
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 40))
                        .foregroundStyle(.white.opacity(0.5))
                    Text("Paroles indisponibles")
                        .font(.headline)
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                }
            }
        }
        .task(id: track.id) {
            isLoading = true
            lyrics = await LyricsService.shared.fetchLyrics(for: track)
            isLoading = false
        }
    }
}

// MARK: - Queue Sheet

struct QueueSheet: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.element.id) { idx, track in
                    Button {
                        player.play(track, in: player.queue)
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkView(url: track.artworkURL, size: 44, cornerRadius: 8)
                            VStack(alignment: .leading) {
                                Text(track.title)
                                    .font(.subheadline.weight(idx == player.currentIndex ? .bold : .regular))
                                    .foregroundStyle(idx == player.currentIndex ? settings.accentColor : .primary)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if idx == player.currentIndex {
                                Image(systemName: "waveform")
                                    .foregroundStyle(settings.accentColor)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    player.removeFromQueue(at: offsets)
                }
            }
            .navigationTitle("File d'attente (\(player.queue.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 10-Band Equalizer Sheet

struct EqualizerSheet: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Activer l'égaliseur", isOn: $settings.settings.eqEnabled)
                }

                Section("Préréglages") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(EqPreset.all) { preset in
                                Button(preset.name) {
                                    settings.applyEqPreset(preset)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Bandes (dB)") {
                    ForEach(0..<10, id: \.self) { i in
                        HStack {
                            Text("\(EqPreset.labels[i]) Hz")
                                .font(.caption.monospacedDigit())
                                .frame(width: 52, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { settings.settings.eqBands.indices.contains(i) ? settings.settings.eqBands[i] : 0 },
                                    set: { val in
                                        if settings.settings.eqBands.count == 10 {
                                            settings.settings.eqBands[i] = val
                                        }
                                    }
                                ),
                                in: -12...12,
                                step: 0.5
                            )
                            Text(String(format: "%+.0f", settings.settings.eqBands.indices.contains(i) ? settings.settings.eqBands[i] : 0))
                                .font(.caption.monospacedDigit())
                                .frame(width: 30, alignment: .trailing)
                        }
                    }
                }
            }
            .navigationTitle("Égaliseur 10 bandes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Settings View

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var remote: DesktopRemoteController

    @State private var showEq = false
    @State private var showRemote = false
    @State private var showWipeAlert = false
    @State private var cacheCleared = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Apparence") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Couleur d'accent").font(.subheadline)
                        HStack(spacing: 14) {
                            ForEach(AccentOption.presets) { option in
                                Circle()
                                    .fill(Color(hex: option.hex))
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white, lineWidth: settings.settings.accentHex == option.hex ? 3 : 0)
                                    )
                                    .onTapGesture {
                                        settings.settings.accentHex = option.hex
                                    }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Lecture & InnerTube") {
                    Toggle("Audio complet via InnerTube", isOn: $settings.settings.useInnerTube)
                    Toggle("Radio automatique en fin de file", isOn: $settings.settings.autoplayRadio)

                    Picker("Vitesse de lecture", selection: $settings.settings.playbackRate) {
                        Text("0.75x").tag(Float(0.75))
                        Text("1.0x (Normal)").tag(Float(1.0))
                        Text("1.25x").tag(Float(1.25))
                        Text("1.5x").tag(Float(1.5))
                        Text("2.0x").tag(Float(2.0))
                    }
                    .onChange(of: settings.settings.playbackRate) { _, newRate in
                        player.applyPlaybackRate(newRate)
                    }
                }

                Section("Audio") {
                    Button { showEq = true } label: {
                        HStack {
                            Label("Égaliseur 10 bandes", systemImage: "slider.vertical.3")
                            Spacer()
                            Text(settings.settings.eqEnabled ? "Activé" : "Désactivé")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button { showRemote = true } label: {
                        HStack {
                            Label("Contrôler mon PC (Wi-Fi)", systemImage: "desktopcomputer")
                            Spacer()
                            Text(remote.connectedPC?.host ?? (remote.discoveredPCs.isEmpty ? "Rechercher" : "\(remote.discoveredPCs.count) détecté"))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Données & Cache") {
                    Button {
                        Task {
                            await InnerTubeService.shared.clearCache()
                            cacheCleared = true
                        }
                    } label: {
                        HStack {
                            Text("Vider le cache InnerTube")
                            Spacer()
                            if cacheCleared {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                        }
                    }

                    Button("Effacer l'historique d'écoute", role: .destructive) {
                        library.clearHistory()
                    }

                    Button("Réinitialiser favoris et playlists", role: .destructive) {
                        showWipeAlert = true
                    }
                }

                Section("À propos") {
                    HStack {
                        Text("InterMusic iOS")
                        Spacer()
                        Text("v1.3.9").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Réglages")
            .sheet(isPresented: $showEq) {
                EqualizerSheet().environmentObject(settings)
            }
            .sheet(isPresented: $showRemote) {
                RemoteControlSheet()
                    .environmentObject(remote)
                    .environmentObject(settings)
            }
            .alert("Tout effacer ?", isPresented: $showWipeAlert) {
                Button("Effacer", role: .destructive) { library.wipeAll() }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Tes favoris, playlists locales et historique seront supprimés.")
            }
        }
    }
}

// MARK: - Reusable Components

struct TrackRow: View {
    let track: Track
    let allTracks: [Track]
    let onPickPlaylist: (Track) -> Void

    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var settings: SettingsStore

    private var isCurrent: Bool {
        player.currentTrack?.id == track.id
    }

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: track.artworkURL, size: 50, cornerRadius: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.subheadline.weight(isCurrent ? .bold : .semibold))
                    .foregroundStyle(isCurrent ? settings.accentColor : .white)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if isCurrent {
                Image(systemName: "waveform")
                    .font(.caption)
                    .foregroundStyle(settings.accentColor)
            } else {
                Text(track.durationText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button {
                library.toggleFavorite(track)
            } label: {
                Image(systemName: library.contains(track) ? "heart.fill" : "heart")
                    .foregroundStyle(library.contains(track) ? settings.accentColor : .secondary)
                    .padding(.leading, 4)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(isCurrent ? Color.white.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .onTapGesture {
            player.play(track, in: allTracks)
        }
        .contextMenu {
            Button { player.playNext(track) } label: {
                Label("Lire ensuite", systemImage: "text.insert")
            }
            Button { player.enqueue(track) } label: {
                Label("Ajouter à la file", systemImage: "text.append")
            }
            Button { onPickPlaylist(track) } label: {
                Label("Ajouter à une playlist", systemImage: "text.badge.plus")
            }
            Button { library.toggleFavorite(track) } label: {
                Label(
                    library.contains(track) ? "Retirer des favoris" : "Ajouter aux favoris",
                    systemImage: library.contains(track) ? "heart.slash" : "heart"
                )
            }
        }
    }
}

struct AlbumCard: View {
    let album: Album

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ArtworkView(url: album.artworkURL, size: 150, cornerRadius: 16)
                .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
            Text(album.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(album.artist)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 150)
    }
}

struct ArtistCard: View {
    let artist: Artist

    var body: some View {
        VStack(spacing: 8) {
            ArtworkView(url: artist.artworkURL, size: 106, cornerRadius: 53)
                .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
            Text(artist.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .frame(width: 108)
    }
}

struct ArtworkView: View {
    let url: URL?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                ZStack {
                    Color(.secondarySystemBackground)
                    Image(systemName: "music.note")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Remote PC Control Sheet (Wi-Fi)

struct RemoteControlSheet: View {
    @EnvironmentObject private var remote: DesktopRemoteController
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var manualIP = ""

    var body: some View {
        NavigationStack {
            List {
                if let pc = remote.connectedPC {
                    Section("Connecté à \(pc.host)") {
                        if let st = remote.remoteState {
                            HStack(spacing: 14) {
                                ArtworkView(url: st.artworkURL, size: 64, cornerRadius: 12)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(st.title).font(.headline).lineLimit(1)
                                    Text(st.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .padding(.vertical, 6)

                            HStack(spacing: 36) {
                                Spacer()
                                Button { remote.sendAction("prev") } label: {
                                    Image(systemName: "backward.fill").font(.title2)
                                }
                                Button { remote.sendAction("toggle") } label: {
                                    Image(systemName: st.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                        .font(.system(size: 52))
                                        .foregroundStyle(settings.accentColor)
                                }
                                Button { remote.sendAction("next") } label: {
                                    Image(systemName: "forward.fill").font(.title2)
                                }
                                Spacer()
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 8)
                        } else {
                            ProgressView("Connexion à \(pc.host)...")
                        }

                        if let err = remote.errorMessage {
                            Text(err).font(.caption).foregroundStyle(.red)
                        }

                        Button("Se déconnecter", role: .destructive) {
                            remote.disconnect()
                        }
                    }
                }

                Section("Ordinateurs détectés sur le Wi-Fi") {
                    if remote.discoveredPCs.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Recherche d'InterMusic PC sur le réseau local...")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(remote.discoveredPCs) { pc in
                            Button {
                                remote.connect(to: pc)
                            } label: {
                                HStack {
                                    Label(pc.host, systemImage: "desktopcomputer")
                                    Spacer()
                                    Text(pc.ip).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("Connexion manuelle (IP locale)") {
                    HStack {
                        TextField("Ex: 192.168.1.25", text: $manualIP)
                            .keyboardType(.decimalPad)
                        Button("Connecter") {
                            remote.connectManual(ip: manualIP)
                        }
                        .disabled(manualIP.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle("Contrôler le PC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .onAppear {
                remote.startDiscovery()
            }
        }
    }
}

// MARK: - Dedicated PC Remote Tab View (Liquid Glass)

struct PCRemoteTabView: View {
    @EnvironmentObject private var remote: DesktopRemoteController
    @EnvironmentObject private var settings: SettingsStore

    @State private var manualIP = ""
    @State private var isDraggingSeek = false
    @State private var seekValue: Double = 0
    @State private var volumeValue: Double = 100
    @State private var isDraggingVol = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    if let pc = remote.connectedPC {
                        // Connected PC Header Pill
                        HStack {
                            HStack(spacing: 8) {
                                Circle().fill(Color.green).frame(width: 9, height: 9)
                                Text(pc.host).font(.subheadline.bold())
                                Text("(\(pc.ip))").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Déconnecter") {
                                remote.disconnect()
                            }
                            .font(.caption.bold())
                            .foregroundStyle(.red)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .liquidGlass(cornerRadius: 18, opacity: 0.25)

                        if let st = remote.remoteState {
                            // Main Liquid Glass Remote Player Card
                            VStack(spacing: 18) {
                                ArtworkView(url: st.artworkURL, size: 220, cornerRadius: 20)
                                    .shadow(color: .black.opacity(0.5), radius: 20, y: 10)

                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(st.title)
                                            .font(.title3.bold())
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(st.artist)
                                            .font(.subheadline)
                                            .foregroundStyle(.white.opacity(0.72))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button {
                                        remote.sendAction("like")
                                    } label: {
                                        Image(systemName: st.isLiked ? "heart.fill" : "heart")
                                            .font(.title2)
                                            .foregroundStyle(st.isLiked ? settings.accentColor : .white.opacity(0.75))
                                            .frame(width: 42, height: 42)
                                            .background(.ultraThinMaterial, in: Circle())
                                    }
                                }

                                // Interactive Seek Bar for PC
                                VStack(spacing: 6) {
                                    Slider(
                                        value: Binding(
                                            get: { isDraggingSeek ? seekValue : st.currentTime },
                                            set: { seekValue = $0 }
                                        ),
                                        in: 0...max(1, st.duration),
                                        onEditingChanged: { editing in
                                            isDraggingSeek = editing
                                            if !editing {
                                                remote.sendAction("seek", value: seekValue)
                                            }
                                        }
                                    )
                                    .tint(.white)

                                    HStack {
                                        Text(Track.formatTime(isDraggingSeek ? seekValue : st.currentTime))
                                        Spacer()
                                        Text(Track.formatTime(st.duration))
                                    }
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.65))
                                }

                                // Transport Controls (-15s, Prev, Play/Pause, Next, +15s)
                                HStack(spacing: 22) {
                                    Button {
                                        remote.sendAction("seek", value: max(0, st.currentTime - 15))
                                    } label: {
                                        Image(systemName: "gobackward.15")
                                            .font(.title3)
                                            .foregroundStyle(.white.opacity(0.8))
                                    }

                                    Button { remote.sendAction("prev") } label: {
                                        Image(systemName: "backward.fill")
                                            .font(.title2)
                                            .foregroundStyle(.white)
                                    }

                                    Button { remote.sendAction("toggle") } label: {
                                        ZStack {
                                            Circle()
                                                .fill(settings.accentColor.gradient)
                                                .frame(width: 64, height: 64)
                                                .shadow(color: settings.accentColor.opacity(0.45), radius: 12, y: 4)
                                            Image(systemName: st.isPlaying ? "pause.fill" : "play.fill")
                                                .font(.title)
                                                .foregroundStyle(.white)
                                        }
                                    }

                                    Button { remote.sendAction("next") } label: {
                                        Image(systemName: "forward.fill")
                                            .font(.title2)
                                            .foregroundStyle(.white)
                                    }

                                    Button {
                                        remote.sendAction("seek", value: min(st.duration, st.currentTime + 15))
                                    } label: {
                                        Image(systemName: "goforward.15")
                                            .font(.title3)
                                            .foregroundStyle(.white.opacity(0.8))
                                    }
                                }

                                // Volume Control Bar for PC
                                HStack(spacing: 12) {
                                    Button {
                                        remote.sendAction("mute")
                                    } label: {
                                        Image(systemName: st.isMuted || st.volume <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                            .foregroundStyle(st.isMuted ? .red : .white.opacity(0.85))
                                    }

                                    Slider(
                                        value: Binding(
                                            get: { isDraggingVol ? volumeValue : st.volume },
                                            set: { volumeValue = $0 }
                                        ),
                                        in: 0...100,
                                        onEditingChanged: { editing in
                                            isDraggingVol = editing
                                            if !editing {
                                                remote.sendAction("volume", value: volumeValue)
                                            }
                                        }
                                    )
                                    .tint(settings.accentColor)

                                    Text("\(Int(isDraggingVol ? volumeValue : st.volume))%")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.7))
                                        .frame(width: 36, alignment: .trailing)
                                }
                                .padding(.top, 4)
                            }
                            .padding(20)
                            .liquidGlass(cornerRadius: 26, opacity: 0.30)
                        } else {
                            ProgressView("Connexion à \(pc.host)...")
                                .padding(40)
                        }

                        if let err = remote.errorMessage {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    } else {
                        // Discovery Card
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Image(systemName: "desktopcomputer")
                                    .font(.title2)
                                    .foregroundStyle(settings.accentColor)
                                Text("Ordinateurs sur le Wi-Fi")
                                    .font(.headline)
                                Spacer()
                                ProgressView()
                            }

                            if remote.discoveredPCs.isEmpty {
                                Text("Lance InterMusic sur ton PC (même réseau Wi-Fi) pour le détecter automatiquement.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(remote.discoveredPCs) { pc in
                                    Button {
                                        remote.connect(to: pc)
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(pc.host).font(.headline).foregroundStyle(.white)
                                                Text(pc.ip).font(.caption).foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Text("Connecter")
                                                .font(.caption.bold())
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(settings.accentColor, in: Capsule())
                                                .foregroundStyle(.white)
                                        }
                                        .padding(12)
                                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(18)
                        .liquidGlass(cornerRadius: 22, opacity: 0.25)

                        // Manual IP Card
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Connexion manuelle (IP locale)")
                                .font(.headline)
                            HStack(spacing: 10) {
                                TextField("Ex: 192.168.1.25", text: $manualIP)
                                    .keyboardType(.decimalPad)
                                    .padding(10)
                                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                                Button("Connecter") {
                                    remote.connectManual(ip: manualIP)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(manualIP.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                        .padding(18)
                        .liquidGlass(cornerRadius: 22, opacity: 0.22)
                    }
                }
                .padding()
                .padding(.bottom, 100)
            }
            .background {
                if let url = remote.remoteState?.artworkURL {
                    AmbientArtworkBackdrop(url: url, accent: settings.accentColor)
                } else {
                    Color.black.ignoresSafeArea()
                }
            }
            .navigationTitle("Contrôle PC")
            .onAppear {
                remote.startDiscovery()
            }
        }
    }
}
