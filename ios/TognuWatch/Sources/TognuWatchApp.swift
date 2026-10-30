import SwiftUI
import CoreLocation

@main
struct TognuWatchApp: App {
    @StateObject private var favorites = FavoriteStore.shared
    @StateObject private var locator = NearbyLocator()

    init() {
        PhoneSync.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(favorites)
                .environmentObject(locator)
        }
        .backgroundTask(.watchConnectivity) {
            await PhoneSync.shared.drainPending()
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var favorites: FavoriteStore
    @EnvironmentObject private var locator: NearbyLocator
    @Environment(\.scenePhase) private var scenePhase

    private var byDistance: [FavoriteStation] {
        guard let here = locator.location else { return favorites.favorites }
        return favorites.favorites.sorted { distance($0, here) < distance($1, here) }
    }

    private var nearby: FavoriteStation? {
        guard let here = locator.location, let first = byDistance.first,
              distance(first, here) <= StationRelevance.radius else { return nil }
        return first
    }

    var body: some View {
        NavigationStack {
            if favorites.favorites.isEmpty {
                Text("Vælg stationer i iPhone-appen.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            } else if let near = nearby {
                BoardView(favorite: near)
                    .id(near.stationId)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink {
                                StationList(stations: byDistance)
                            } label: {
                                Image(systemName: "list.bullet")
                            }
                        }
                    }
            } else {
                StationList(stations: byDistance)
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { locator.start() } else { locator.stop() }
        }
        .task(id: favorites.favorites) {
            await StationRelevance.update(favorites.favorites)
        }
    }

    private func distance(_ fav: FavoriteStation, _ here: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: fav.latitude, longitude: fav.longitude).distance(from: here)
    }
}

private struct StationList: View {
    let stations: [FavoriteStation]

    var body: some View {
        List(stations) { fav in
            NavigationLink(fav.name) {
                BoardView(favorite: fav)
            }
        }
        .navigationTitle("Stationer")
    }
}

struct BoardView: View {
    let favorite: FavoriteStation

    @State private var departures: [Departure] = []
    @State private var loaded = false
    @State private var now = Date()

    private let api = APIClient()

    private var visible: [Departure] {
        DepartureProjection.upcoming(
            departures.filter { favorite.shows(line: $0.line) },
            now: now
        )
    }

    var body: some View {
        List {
            if visible.isEmpty {
                Text(loaded ? "Ingen kommende afgange" : "Henter…")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(visible.enumerated()), id: \.offset) { _, d in
                    DepartureRow(departure: d, now: now)
                }
            }
        }
        .navigationTitle(favorite.name)
        .task(id: favorite.stationId) {
            while !Task.isCancelled {
                now = .now
                await refresh()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    private func refresh() async {
        if let fresh = try? await api.state(stations: [favorite.stationId]) {
            departures = fresh[favorite.stationId] ?? []
            loaded = true
        }
    }
}

private struct DepartureRow: View {
    let departure: Departure
    let now: Date

    var body: some View {
        HStack(spacing: 6) {
            WatchLineBadge(line: departure.line, fontSize: 14)
            VStack(alignment: .leading, spacing: 0) {
                Text(departure.destination)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("Spor \(departure.track ?? "–")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(departure.minutes(from: now)) min")
                    .font(.system(size: 15, weight: .bold).monospacedDigit())
                if departure.delayMinutes > 0 {
                    Text("+\(departure.delayMinutes)")
                        .font(.caption2.bold())
                        .foregroundStyle(.red)
                }
            }
        }
    }
}
