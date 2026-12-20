import Foundation
import Combine

enum AppGroup {
    static let id = "group.dk.zoren.tognu"
}

/// WatchConnectivity keys: the iPhone pushes the full favorites list as application context,
/// the watch sends favorites added on the watch as user info.
enum FavoriteSync {
    static let contextKey = "favorites"
    static let addedKey = "addedFavorite"
}

@MainActor
final class FavoriteStore: ObservableObject {
    static let shared = FavoriteStore()

    @Published private(set) var favorites: [FavoriteStation]

    private let defaults: UserDefaults
    nonisolated private static let key = "favorites.v1"

    private init() {
        self.defaults = UserDefaults(suiteName: AppGroup.id) ?? .standard
        self.favorites = Self.load()
    }

    /// Off-main read for widget extensions and App Intents.
    nonisolated static func load() -> [FavoriteStation] {
        let defaults = UserDefaults(suiteName: AppGroup.id) ?? .standard
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([FavoriteStation].self, from: data)
        else { return [] }
        return decoded
    }

    func contains(_ stationId: String) -> Bool {
        favorites.contains { $0.stationId == stationId }
    }

    func favorite(for stationId: String) -> FavoriteStation? {
        favorites.first { $0.stationId == stationId }
    }

    func upsert(_ favorite: FavoriteStation) {
        if let idx = favorites.firstIndex(where: { $0.stationId == favorite.stationId }) {
            favorites[idx] = favorite
        } else {
            favorites.append(favorite)
        }
        persist()
    }

    func replaceAll(_ favorites: [FavoriteStation]) {
        self.favorites = favorites
        persist()
    }

    func remove(stationId: String) {
        favorites.removeAll { $0.stationId == stationId }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(favorites) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
