import WidgetKit
import SwiftUI

struct WatchDepartureEntry: TimelineEntry {
    let date: Date
    let stationName: String
    let departures: [Departure]
}

struct WatchDepartureProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WatchDepartureEntry {
        WatchDepartureEntry(date: .now, stationName: "—", departures: [])
    }

    func snapshot(for configuration: StationIntent, in context: Context) async -> WatchDepartureEntry {
        await entries(for: configuration).entries.first ?? placeholder(in: context)
    }

    func timeline(for configuration: StationIntent, in context: Context) async -> Timeline<WatchDepartureEntry> {
        let (entries, fetched) = await entries(for: configuration)
        let reload = Date.now.addingTimeInterval(fetched ? 10 * 60 : 2 * 60)
        return Timeline(entries: entries, policy: .after(reload))
    }

    func recommendations() -> [AppIntentRecommendation<StationIntent>] {
        FavoriteStore.load().map {
            AppIntentRecommendation(intent: StationIntent(station: StationEntity($0)), description: $0.name)
        }
    }

    /// One entry per minute from a single fetch, so the minute countdown stays current between reloads.
    private func entries(for configuration: StationIntent) async -> (entries: [WatchDepartureEntry], fetched: Bool) {
        let favorites = FavoriteStore.load()
        let configured = configuration.station.flatMap { s in favorites.first { $0.stationId == s.id } }
        guard let fav = configured ?? favorites.first else {
            return ([WatchDepartureEntry(date: .now, stationName: "Ingen favoritter", departures: [])], true)
        }
        let state = try? await APIClient().state(stations: [fav.stationId])
        let shown = (state?[fav.stationId] ?? []).filter { fav.shows(line: $0.line) }
        // Feed times are whole minutes; aligning entries to :00 keeps the rounded-up countdown exact.
        let start = Date(timeIntervalSince1970: floor(Date.now.timeIntervalSince1970 / 60) * 60)
        let entries = (0..<10).map { i in
            let date = start.addingTimeInterval(Double(i) * 60)
            return WatchDepartureEntry(
                date: date,
                stationName: fav.name,
                departures: DepartureProjection.upcoming(shown, now: date)
            )
        }
        return (entries, state != nil)
    }
}

struct TognuWatchWidgetEntryView: View {
    let entry: WatchDepartureEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryInline: inline
        default: rectangular
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.stationName)
                .font(.headline)
                .lineLimit(1)
                .widgetAccentable()
            if entry.departures.isEmpty {
                Text("Ingen afgange")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(entry.departures.prefix(3).enumerated()), id: \.offset) { _, d in
                HStack(spacing: 4) {
                    WatchLineBadge(line: d.line, fontSize: 11)
                    Text(d.destination)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text("\(d.minutes(from: entry.date))m")
                        .font(.caption.bold().monospacedDigit())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var circular: some View {
        if let d = entry.departures.first {
            VStack(spacing: 0) {
                Text(d.line).font(.system(size: 14, weight: .heavy))
                Text("\(d.minutes(from: entry.date))")
                    .font(.system(size: 20, weight: .bold).monospacedDigit())
            }
        } else {
            Image(systemName: "tram.fill")
        }
    }

    private var inline: some View {
        if let d = entry.departures.first {
            Text("\(d.line) \(d.minutes(from: entry.date)) min \(d.destination)")
        } else {
            Text(entry.stationName)
        }
    }
}

struct TognuWatchWidget: Widget {
    let kind: String = WatchWidgetKind.departures

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: StationIntent.self, provider: WatchDepartureProvider()) { entry in
            TognuWatchWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Departures")
        .description("Next trains at your favorite station.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct TognuWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        TognuWatchWidget()
    }
}
