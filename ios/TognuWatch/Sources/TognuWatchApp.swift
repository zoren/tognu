import SwiftUI
import CoreLocation
import WidgetKit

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

enum Route: Hashable {
    case list
    case add
    case board(stationId: String)
}

struct ContentView: View {
    @EnvironmentObject private var favorites: FavoriteStore
    @EnvironmentObject private var locator: NearbyLocator
    @Environment(\.scenePhase) private var scenePhase

    @State private var path: [Route] = []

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
        NavigationStack(path: $path) {
            Group {
                if let near = nearby {
                    BoardView(favorite: near)
                        .id(near.stationId)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                NavigationLink(value: Route.list) {
                                    Image(systemName: "list.bullet")
                                }
                            }
                        }
                } else {
                    StationList(stations: byDistance)
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .list:
                    StationList(stations: byDistance)
                case .add:
                    AddStationView(onPick: add)
                case .board(let id):
                    if let fav = favorites.favorite(for: id) {
                        BoardView(favorite: fav)
                    }
                }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { locator.start() } else { locator.stop() }
        }
        .task(id: favorites.favorites) {
            await StationRelevance.update(favorites.favorites)
        }
    }

    /// Adds the station as a favorite (synced to the iPhone) and opens its board.
    private func add(_ station: Station) {
        if !favorites.contains(station.id) {
            let fav = FavoriteStation(
                stationId: station.id,
                name: station.name,
                latitude: station.latitude,
                longitude: station.longitude,
                hiddenLines: []
            )
            favorites.upsert(fav)
            PhoneSync.shared.sendAdded(fav)
            WidgetCenter.shared.reloadAllTimelines()
        }
        // A nearby station becomes the root board by itself.
        path = nearby?.stationId == station.id ? [] : [.board(stationId: station.id)]
    }

    private func distance(_ fav: FavoriteStation, _ here: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: fav.latitude, longitude: fav.longitude).distance(from: here)
    }
}

private struct StationList: View {
    let stations: [FavoriteStation]

    var body: some View {
        List {
            NavigationLink(value: Route.add) {
                Label("Tilføj station", systemImage: "plus")
            }
            ForEach(stations) { fav in
                NavigationLink(fav.name, value: Route.board(stationId: fav.stationId))
            }
        }
        .navigationTitle("Stationer")
    }
}

/// Search all stations by name; without a query, the nearest come first.
private struct AddStationView: View {
    let onPick: (Station) -> Void

    @EnvironmentObject private var favorites: FavoriteStore
    @EnvironmentObject private var locator: NearbyLocator
    @State private var query = ""

    private var matches: [Station] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let found = q.isEmpty ? StationCatalog.all : StationCatalog.all.filter { $0.name.lowercased().contains(q) }
        guard let here = locator.location else { return found }
        return found.sorted { distance($0, here) < distance($1, here) }
    }

    var body: some View {
        List(matches) { station in
            Button { onPick(station) } label: {
                HStack {
                    Text(station.name)
                    Spacer(minLength: 4)
                    if favorites.contains(station.id) {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                    } else if let here = locator.location {
                        Text(Measurement(value: distance(station, here), unit: UnitLength.meters)
                            .formatted(.measurement(width: .abbreviated, usage: .road)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Søg station")
        .navigationTitle("Tilføj")
    }

    private func distance(_ station: Station, _ here: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: station.latitude, longitude: station.longitude).distance(from: here)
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
