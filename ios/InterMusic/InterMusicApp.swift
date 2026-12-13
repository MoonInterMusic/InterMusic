import SwiftUI

@main
struct InterMusicApp: App {
    @StateObject private var catalog = CatalogViewModel()
    @StateObject private var library = MusicLibrary()
    @StateObject private var settings = SettingsStore()
    @StateObject private var player = MusicPlayer()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(catalog)
                .environmentObject(library)
                .environmentObject(settings)
                .environmentObject(player)
                .tint(settings.accentColor)
                .preferredColorScheme(.dark)
                .onAppear {
                    player.settingsStore = settings
                    player.library = library
                }
                .task {
                    if catalog.tracks.isEmpty {
                        await catalog.loadHome()
                    }
                }
        }
    }
}
