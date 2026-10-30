import Foundation
import WatchConnectivity
import WidgetKit

/// Receives favorites pushed by the iPhone app and stores them locally,
/// so the watch keeps working on cellular when the phone is away.
final class PhoneSync: NSObject, WCSessionDelegate {
    static let shared = PhoneSync()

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
        if state == .activated {
            apply(session.receivedApplicationContext)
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
            guard favorites != FavoriteStore.shared.favorites else { return }
            FavoriteStore.shared.replaceAll(favorites)
            WidgetCenter.shared.reloadAllTimelines()
            await StationRelevance.update(favorites)
        }
    }
}
