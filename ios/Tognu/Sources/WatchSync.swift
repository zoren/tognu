import Foundation
import Combine
import WatchConnectivity
import WidgetKit

/// Pushes favorites (including hidden lines) to the watch as application context.
/// The watch keeps its own copy, so it works on cellular without the phone.
/// Favorites added on the watch arrive as user info and are merged in here.
@MainActor
final class WatchSync: NSObject, WCSessionDelegate {
    static let shared = WatchSync()

    private var cancellable: AnyCancellable?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        cancellable = FavoriteStore.shared.$favorites
            .dropFirst()
            .sink { [weak self] in self?.push($0) }
    }

    private func push(_ favorites: [FavoriteStation]) {
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled,
              let data = try? JSONEncoder().encode(favorites)
        else { return }
        try? session.updateApplicationContext([FavoriteSync.contextKey: data])
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.push(FavoriteStore.shared.favorites) }
    }

    /// A favorite added on the watch. Adding it here pushes the full list back,
    /// which confirms it to the watch.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[FavoriteSync.addedKey] as? Data,
              let favorite = try? JSONDecoder().decode(FavoriteStation.self, from: data)
        else { return }
        Task { @MainActor in
            let store = FavoriteStore.shared
            if store.contains(favorite.stationId) {
                self.push(store.favorites)
            } else {
                store.upsert(favorite)
                // The app may be running in the background here, with no view to notice the change.
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
