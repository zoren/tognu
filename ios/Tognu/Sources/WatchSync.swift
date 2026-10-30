import Foundation
import Combine
import WatchConnectivity

/// Pushes favorites (including hidden lines) to the watch as application context.
/// The watch keeps its own copy, so it works on cellular without the phone.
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

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
