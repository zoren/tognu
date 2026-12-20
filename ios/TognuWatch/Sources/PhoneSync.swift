import Foundation
import WatchConnectivity
import WidgetKit

/// Receives favorites pushed by the iPhone app and stores them locally,
/// so the watch keeps working on cellular when the phone is away.
/// Favorites added on the watch are queued to the iPhone and kept locally
/// until the iPhone's list includes them.
final class PhoneSync: NSObject, WCSessionDelegate {
    static let shared = PhoneSync()

    private static let pendingKey = "watchAddedPending.v1"
    private let defaults = UserDefaults(suiteName: AppGroup.id) ?? .standard

    /// Station ids added on the watch that the iPhone hasn't confirmed yet.
    private var pending: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.pendingKey) ?? []) }
        set { defaults.set(Array(newValue), forKey: Self.pendingKey) }
    }

    @MainActor
    func sendAdded(_ favorite: FavoriteStation) {
        pending.insert(favorite.stationId)
        transfer(favorite)
    }

    private func transfer(_ favorite: FavoriteStation) {
        let session = WCSession.default
        guard session.activationState == .activated,
              let data = try? JSONEncoder().encode(favorite) else { return }
        let queued = session.outstandingUserInfoTransfers.contains {
            ($0.userInfo[FavoriteSync.addedKey] as? Data) == data
        }
        if !queued {
            session.transferUserInfo([FavoriteSync.addedKey: data])
        }
    }

    func activate() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Keeps a `.watchConnectivity` background task alive until queued context is delivered.
    func drainPending() async {
        activate()
        for _ in 0..<20 {
            let session = WCSession.default
            if session.activationState == .activated && !session.hasContentPending { return }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        apply(session.receivedApplicationContext)
        Task { @MainActor in
            // Re-send watch adds the iPhone hasn't confirmed yet (e.g. made before activation).
            for id in pending {
                if let fav = FavoriteStore.shared.favorite(for: id) { transfer(fav) }
            }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        apply(context)
    }

    private func apply(_ context: [String: Any]) {
        guard let data = context[FavoriteSync.contextKey] as? Data,
              let favorites = try? JSONDecoder().decode([FavoriteStation].self, from: data)
        else { return }
        Task { @MainActor in
            let local = FavoriteStore.shared.favorites
            let phoneIds = Set(favorites.map(\.stationId))
            pending.subtract(phoneIds)
            let unconfirmed = local.filter { pending.contains($0.stationId) }
            let merged = favorites + unconfirmed
            guard merged != local else { return }
            FavoriteStore.shared.replaceAll(merged)
            WidgetCenter.shared.reloadAllTimelines()
            await StationRelevance.update(merged)
        }
    }
}
