import AppIntents
import CoreLocation
import WidgetKit

enum WatchWidgetKind {
    static let departures = "TognuWatchWidget"
}

struct StationEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Station"
    static var defaultQuery = StationQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(_ favorite: FavoriteStation) {
        self.id = favorite.stationId
        self.name = favorite.name
    }
}

struct StationQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        FavoriteStore.load()
            .filter { identifiers.contains($0.stationId) }
            .map(StationEntity.init)
    }

    func suggestedEntities() async throws -> [StationEntity] {
        FavoriteStore.load().map(StationEntity.init)
    }
}

struct StationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Station"

    @Parameter(title: "Station")
    var station: StationEntity?

    init() {}

    init(station: StationEntity) {
        self.station = station
    }
}

enum StationRelevance {
    /// How close you need to be for a favorite to count as "nearby".
    static let radius: CLLocationDistance = 500

    /// Tells the Smart Stack to surface the departures widget for a favorite
    /// whenever the watch is within `radius` of it.
    static func update(_ favorites: [FavoriteStation]) async {
        let intents = favorites.map { fav in
            RelevantIntent(
                StationIntent(station: StationEntity(fav)),
                widgetKind: WatchWidgetKind.departures,
                relevance: .location(CLCircularRegion(
                    center: CLLocationCoordinate2D(latitude: fav.latitude, longitude: fav.longitude),
                    radius: radius,
                    identifier: fav.stationId
                ))
            )
        }
        try? await RelevantIntentManager.shared.updateRelevantIntents(intents)
    }
}
