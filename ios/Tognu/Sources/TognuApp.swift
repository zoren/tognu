import SwiftUI
import WidgetKit

@main
struct TognuApp: App {
    @StateObject private var favorites = FavoriteStore.shared

    init() {
        WatchSync.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(favorites)
                .onChange(of: favorites.favorites) {
                    WidgetCenter.shared.reloadAllTimelines()
                }
        }
    }
}
