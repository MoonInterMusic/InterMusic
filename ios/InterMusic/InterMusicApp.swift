import SwiftUI

@main
struct InterMusicApp: App {
    @StateObject private var catalog = CatalogViewModel()
    @StateObject private var library = MusicLibrary()
    @StateObject private var player = MusicPlayer()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(catalog)
                .environmentObject(library)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .task {
                    await catalog.loadHome()
                }
        }
    }
}
