import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var catalog: CatalogViewModel
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var player: MusicPlayer

    @State private var selectedTab = 0
    @State private var showNowPlaying = false
    @State private var playlistPickerTrack: Track?

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                HomeView(onPickPlaylist: { playlistPickerTrack = $0 })
                    .tabItem { Label("Accueil", systemImage: "house.fill") }
                    .tag(0)

                SearchView(onPickPlaylist: { playlistPickerTrack = $0 })
                    .tabItem { Label("Recherche", systemImage: "magnifyingglass") }
                    .tag(1)

                LibraryView(onPickPlaylist: { playlistPickerTrack = $0 })
                    .tabItem { Label("Bibliothèque", systemImage: "books.vertical.fill") }
                    .tag(2)

                SettingsView()
                    .tabItem { Label("Paramètres", systemImage: "gearshape.fill") }
                    .tag(3)
            }
            .tint(settings.accentColor)

            if player.currentTrack != nil {
                MiniPlayerBar(showNowPlaying: $showNowPlaying)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 54)
            }
        }
        .sheet(isPresented: $showNowPlaying) {
            NowPlayingSheet(onPickPlaylist: { playlistPickerTrack = $0 })
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(settings)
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

// MARK: - Home View (Genres, Charts, Albums, Artists)

struct HomeView: View {
    @EnvironmentObject private var catalog: CatalogViewModel
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var settings: SettingsStore

    let onPickPlaylist: (Track) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Genres horizontal bar
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            GenrePill(
                                title: "Tous",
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
                        ProgressView("Chargement du catalogue...")
                            .frame(maxWidth: .infinity, minHeight: 200)
                    } else {
                        if let err = catalog.errorMessage {
                            VStack(spacing: 10) {
                                Text(err).foregroundStyle(.secondary)
                                Button("Réessayer") {
                                    Task { await catalog.loadHome(genre: catalog.selectedGenre) }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                        }

                        if !catalog.albums.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(catalog.selectedGenre == nil ? "Albums du moment" : "Albums · \(catalog.selectedGenre!.name)")
                                    .font(.title3.bold())
                                    .padding(.horizontal)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 14) {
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
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Artistes")
                                    .font(.title3.bold())
                                    .padding(.horizontal)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 14) {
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
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(catalog.selectedGenre == nil ? "Top titres" : "Titres · \(catalog.selectedGenre!.name)")
                                        .font(.title3.bold())
                                    Spacer()
                                    Button {
                                        if let first = catalog.tracks.first {
                                            player.play(first, in: catalog.tracks)
                                        }
                                    } label: {
                                        Label("Tout lire", systemImage: "play.fill")
                                            .font(.caption.bold())
                                    }
                                    .buttonStyle(.bordered)
                                }
                                .padding(.horizontal)

                                LazyVStack(spacing: 4) {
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
                .padding(.bottom, player.currentTrack != nil ? 80 : 16)
            }
            .navigationTitle("InterMusic")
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

struct GenrePill: View {
    let title: String
    let color: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isSelected ? color : Color(.secondarySystemBackground))
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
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
                VStack(alignment: .leading, spacing: 20) {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Explorer par genre")
                                .font(.title3.bold())
                                .padding(.horizontal)

                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                                ForEach(Genre.all) { genre in
                                    NavigationLink {
                                        GenreTracksView(genre: genre, onPickPlaylist: onPickPlaylist)
                                    } label: {
                                        Text(genre.name)
                                            .font(.headline)
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity, minHeight: 68, alignment: .bottomLeading)
                                            .padding(12)
                                            .background(genre.color.gradient)
                                            .clipShape(RoundedRectangle(cornerRadius: 12))
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                    } else {
                        if !catalog.searchArtists.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Artistes").font(.headline).padding(.horizontal)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 14) {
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
                                Text("Albums").font(.headline).padding(.horizontal)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 14) {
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
                                Text("Titres").font(.headline).padding(.horizontal)
                                LazyVStack(spacing: 4) {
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
                .padding(.bottom, player.currentTrack != nil ? 80 : 16)
            }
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
                LazyVStack(spacing: 4) {
                    ForEach(tracks) { track in
                        TrackRow(track: track, allTracks: tracks, onPickPlaylist: onPickPlaylist)
                    }
                }
                .padding()
                .padding(.bottom, player.currentTrack != nil ? 80 : 16)
            }
        }
        .navigationTitle(genre.name)
        .task {
            tracks = (try? await catalog.service.tracks(path: "chart/\(genre.id)/tracks?limit=30")) ?? []
            isLoading = false
        }
    }
}

// MARK: - Library View (Favorites, Playlists, Import, History)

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
                    VStack(alignment: .leading, spacing: 12) {
                        if segment == 0 {
                            if library.favorites.isEmpty {
                                ContentUnavailableView(
                                    "Aucun favori",
                                    systemImage: "heart",
                                    description: Text("Appuie sur le cœur d'un titre pour l'enregistrer ici.")
                                )
                                .padding(.top, 40)
                            } else {
                                HStack {
                                    Button {
                                        if let first = library.favorites.first {
                                            player.play(first, in: library.favorites)
                                        }
                                    } label: {
                                        Label("Tout lire", systemImage: "play.fill")
                                    }
                                    .buttonStyle(.borderedProminent)
                                    Spacer()
                                }
                                .padding(.horizontal)

                                LazyVStack(spacing: 4) {
                                    ForEach(library.favorites) { track in
                                        TrackRow(track: track, allTracks: library.favorites, onPickPlaylist: onPickPlaylist)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        } else if segment == 1 {
                            HStack(spacing: 12) {
                                Button {
                                    showCreatePlaylist = true
                                } label: {
                                    Label("Nouvelle playlist", systemImage: "plus")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)

                                Button {
                                    showImportSheet = true
                                } label: {
                                    Label("Importer", systemImage: "square.and.arrow.down")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.horizontal)

                            if library.playlists.isEmpty {
                                ContentUnavailableView(
                                    "Aucune playlist",
                                    systemImage: "music.note.list",
                                    description: Text("Crée une playlist ou importe un lien Spotify / Deezer.")
                                )
                                .padding(.top, 40)
                            } else {
                                LazyVStack(spacing: 10) {
                                    ForEach(library.playlists) { playlist in
                                        NavigationLink(value: playlist) {
                                            HStack(spacing: 12) {
                                                ArtworkView(url: playlist.artworkURL, size: 54, cornerRadius: 10)
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(playlist.name).font(.headline)
                                                    Text("\(playlist.tracks.count) titres · \(playlist.source)")
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                }
                                                Spacer()
                                                Image(systemName: "chevron.right")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(.horizontal)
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
                                .padding(.top, 6)
                            }
                        } else {
                            if library.history.isEmpty {
                                ContentUnavailableView(
                                    "Historique vide",
                                    systemImage: "clock",
                                    description: Text("Les titres que tu écoutes apparaîtront ici.")
                                )
                                .padding(.top, 40)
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

                                LazyVStack(spacing: 4) {
                                    ForEach(library.history) { track in
                                        TrackRow(track: track, allTracks: library.history, onPickPlaylist: onPickPlaylist)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                    .padding(.bottom, player.currentTrack != nil ? 80 : 16)
                }
            }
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
                VStack(spacing: 16) {
                    ArtworkView(url: playlist.artworkURL, size: 180, cornerRadius: 16)
                    Text(playlist.name).font(.title2.bold())
                    Text("\(playlist.tracks.count) titres · \(playlist.source)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if !playlist.tracks.isEmpty {
                        Button {
                            player.play(playlist.tracks[0], in: playlist.tracks)
                        } label: {
                            Label("Lire la playlist", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.horizontal)

                        LazyVStack(spacing: 4) {
                            ForEach(playlist.tracks) { track in
                                TrackRow(track: track, allTracks: playlist.tracks, onPickPlaylist: onPickPlaylist)
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical)
                .padding(.bottom, player.currentTrack != nil ? 80 : 16)
            }
        }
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
                    Section {
                        Text(errorText).foregroundStyle(.red)
                    }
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
            VStack(spacing: 16) {
                ArtworkView(url: album.artworkURL, size: 200, cornerRadius: 16)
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
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)
                }

                if isLoading {
                    ProgressView().padding()
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(tracks) { track in
                            TrackRow(track: track, allTracks: tracks, onPickPlaylist: onPickPlaylist)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
            .padding(.bottom, player.currentTrack != nil ? 80 : 16)
        }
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
            VStack(alignment: .leading, spacing: 20) {
                VStack(spacing: 12) {
                    ArtworkView(url: artist.artworkURL, size: 150, cornerRadius: 75)
                    Text(artist.name).font(.title.bold())
                    if !topTracks.isEmpty {
                        Button {
                            player.play(topTracks[0], in: topTracks)
                        } label: {
                            Label("Lire les titres", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity)

                if isLoading {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    if !topTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Titres populaires").font(.title3.bold()).padding(.horizontal)
                            LazyVStack(spacing: 4) {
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
                                LazyHStack(spacing: 14) {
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
                                LazyHStack(spacing: 14) {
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
            .padding(.bottom, player.currentTrack != nil ? 80 : 16)
        }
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

// MARK: - Mini Player & Full Now Playing Sheet

struct MiniPlayerBar: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var settings: SettingsStore
    @Binding var showNowPlaying: Bool

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 12) {
                ArtworkView(url: track.artworkURL, size: 42, cornerRadius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(player.isResolving ? "Chargement InnerTube..." : track.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if player.isResolving {
                    ProgressView()
                } else {
                    Button {
                        player.togglePlayback()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                    }
                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.title3)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .onTapGesture { showNowPlaying = true }
        }
    }
}

struct NowPlayingSheet: View {
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showEq = false

    let onPickPlaylist: (Track) -> Void

    var body: some View {
        NavigationStack {
            if let track = player.currentTrack {
                VStack(spacing: 20) {
                    Spacer(minLength: 4)

                    ArtworkView(url: track.artworkURL, size: 280, cornerRadius: 20)
                        .shadow(color: .black.opacity(0.4), radius: 20, y: 10)

                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(track.title)
                                .font(.title2.bold())
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            library.toggleFavorite(track)
                        } label: {
                            Image(systemName: library.contains(track) ? "heart.fill" : "heart")
                                .font(.title2)
                                .foregroundStyle(library.contains(track) ? settings.accentColor : .secondary)
                        }
                    }

                    if !player.activeSourceLabel.isEmpty {
                        HStack {
                            Text(player.activeSourceLabel)
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(settings.accentColor.opacity(0.2))
                                .foregroundStyle(settings.accentColor)
                                .clipShape(Capsule())
                            if let end = player.sleepTimerEnd {
                                Text("Minuterie · \(end, style: .relative)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }

                    // Progress Slider
                    VStack(spacing: 6) {
                        Slider(
                            value: Binding(
                                get: { player.duration > 0 ? player.currentTime / player.duration : 0 },
                                set: { player.seek(to: $0) }
                            ),
                            in: 0...1
                        )
                        .tint(settings.accentColor)

                        HStack {
                            Text(Track.formatTime(player.currentTime))
                            Spacer()
                            Text(Track.formatTime(player.duration))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    // Transport Controls
                    HStack(spacing: 28) {
                        Button {
                            player.toggleShuffle()
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.title3)
                                .foregroundStyle(player.isShuffled ? settings.accentColor : .secondary)
                        }

                        Button {
                            player.previous()
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.title)
                        }

                        Button {
                            player.togglePlayback()
                        } label: {
                            if player.isResolving {
                                ProgressView()
                                    .frame(width: 64, height: 64)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 64))
                                    .foregroundStyle(settings.accentColor)
                            }
                        }

                        Button {
                            player.next()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.title)
                        }

                        Button {
                            player.cycleRepeat()
                        } label: {
                            Image(systemName: player.repeatMode.iconName)
                                .font(.title3)
                                .foregroundStyle(player.repeatMode != .off ? settings.accentColor : .secondary)
                        }
                    }

                    // Bottom Action Bar
                    HStack {
                        Button { showLyrics = true } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "quote.bubble")
                                Text("Paroles").font(.caption2)
                            }
                        }
                        Spacer()
                        Button { showQueue = true } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "list.bullet")
                                Text("File").font(.caption2)
                            }
                        }
                        Spacer()
                        Button { showEq = true } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "slider.vertical.3")
                                Text("EQ").font(.caption2)
                            }
                        }
                        Spacer()
                        Button { onPickPlaylist(track) } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "text.badge.plus")
                                Text("Playlist").font(.caption2)
                            }
                        }
                        Spacer()
                        Menu {
                            Button("Désactiver") { player.setSleepTimer(minutes: nil) }
                            Button("15 minutes") { player.setSleepTimer(minutes: 15) }
                            Button("30 minutes") { player.setSleepTimer(minutes: 30) }
                            Button("45 minutes") { player.setSleepTimer(minutes: 45) }
                            Button("60 minutes") { player.setSleepTimer(minutes: 60) }
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "moon.zzz")
                                Text("Minuterie").font(.caption2)
                            }
                        }
                    }
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)

                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 24)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer") { dismiss() }
                    }
                }
                .sheet(isPresented: $showLyrics) {
                    LyricsSheet(track: track)
                        .environmentObject(player)
                        .environmentObject(settings)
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
            }
        }
    }
}

// MARK: - Synced Lyrics Sheet (LRCLIB)

struct LyricsSheet: View {
    let track: Track
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var lyrics: TrackLyrics?
    @State private var isLoading = true

    private func activeLineId(in lines: [LrcLine]) -> Int? {
        var active: Int?
        for line in lines {
            if line.time <= player.currentTime + 0.3 {
                active = line.id
            } else {
                break
            }
        }
        return active
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Recherche des paroles...")
                } else if let lyrics {
                    if lyrics.instrumental {
                        ContentUnavailableView("Instrumental", systemImage: "music.quarternote.3")
                    } else if !lyrics.syncedLines.isEmpty {
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 18) {
                                    let activeId = activeLineId(in: lyrics.syncedLines)
                                    ForEach(lyrics.syncedLines) { line in
                                        let isActive = line.id == activeId
                                        Text(line.text.isEmpty ? "···" : line.text)
                                            .font(isActive ? .title3.bold() : .body)
                                            .foregroundStyle(isActive ? settings.accentColor : .secondary)
                                            .id(line.id)
                                            .onTapGesture {
                                                player.seekToSeconds(line.time)
                                            }
                                    }
                                }
                                .padding(24)
                            }
                            .onChange(of: activeLineId(in: lyrics.syncedLines)) { _, newId in
                                if let newId {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        proxy.scrollTo(newId, anchor: .center)
                                    }
                                }
                            }
                        }
                    } else if !lyrics.plain.isEmpty {
                        ScrollView {
                            Text(lyrics.plain)
                                .font(.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(24)
                        }
                    } else {
                        ContentUnavailableView("Paroles indisponibles", systemImage: "quote.bubble")
                    }
                } else {
                    ContentUnavailableView("Paroles indisponibles", systemImage: "quote.bubble")
                }
            }
            .navigationTitle("Paroles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .task(id: track.id) {
                isLoading = true
                lyrics = await LyricsService.shared.fetchLyrics(for: track)
                isLoading = false
            }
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
                            ArtworkView(url: track.artworkURL, size: 42, cornerRadius: 6)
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

    @State private var showEq = false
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
                                    .frame(width: 32, height: 32)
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
                    Button {
                        showEq = true
                    } label: {
                        HStack {
                            Label("Égaliseur 10 bandes", systemImage: "slider.vertical.3")
                            Spacer()
                            Text(settings.settings.eqEnabled ? "Activé" : "Désactivé")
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
                        Text("v1.3.4").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Paramètres")
            .sheet(isPresented: $showEq) {
                EqualizerSheet().environmentObject(settings)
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
            ArtworkView(url: track.artworkURL, size: 48, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.subheadline.weight(isCurrent ? .bold : .medium))
                    .foregroundStyle(isCurrent ? settings.accentColor : .primary)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(track.durationText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            Button {
                library.toggleFavorite(track)
            } label: {
                Image(systemName: library.contains(track) ? "heart.fill" : "heart")
                    .foregroundStyle(library.contains(track) ? settings.accentColor : .secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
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
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(url: album.artworkURL, size: 140, cornerRadius: 12)
            Text(album.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(album.artist)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 140)
    }
}

struct ArtistCard: View {
    let artist: Artist

    var body: some View {
        VStack(spacing: 8) {
            ArtworkView(url: artist.artworkURL, size: 100, cornerRadius: 50)
            Text(artist.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .frame(width: 104)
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
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}
