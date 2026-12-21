import WidgetKit
import SwiftUI

struct DepartureEntry: TimelineEntry {
    let date: Date
    let stationName: String
    let departures: [Departure]
}

struct DepartureProvider: TimelineProvider {
    func placeholder(in context: Context) -> DepartureEntry {
        DepartureEntry(date: .now, stationName: "—", departures: [])
    }

    func getSnapshot(in context: Context, completion: @escaping (DepartureEntry) -> Void) {
        Task {
            completion(await entries().entries.first ?? placeholder(in: context))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DepartureEntry>) -> Void) {
        Task {
            let (entries, fetched) = await entries()
            let reload = Date.now.addingTimeInterval(fetched ? 15 * 60 : 2 * 60)
            completion(Timeline(entries: entries, policy: .after(reload)))
        }
    }

    /// One entry per minute from a single fetch, so the minute countdown stays current between reloads.
    /// iOS rations widget reloads, so the entries cover an hour in case the next one comes late.
    private func entries() async -> (entries: [DepartureEntry], fetched: Bool) {
        guard let fav = FavoriteStore.load().first else {
            return ([DepartureEntry(date: .now, stationName: "Ingen favoritter", departures: [])], true)
        }
        let state = try? await APIClient().state(stations: [fav.stationId])
        let shown = (state?[fav.stationId] ?? []).filter { fav.shows(line: $0.line) }
        // Feed times are whole minutes; aligning entries to :00 keeps the rounded-up countdown exact.
        let start = Date(timeIntervalSince1970: floor(Date.now.timeIntervalSince1970 / 60) * 60)
        let entries = (0..<60).map { i in
            let date = start.addingTimeInterval(Double(i) * 60)
            return DepartureEntry(
                date: date,
                stationName: fav.name,
                departures: DepartureProjection.upcoming(shown, now: date)
            )
        }
        return (entries, state != nil)
    }
}

struct TognuWidgetEntryView: View {
    let entry: DepartureEntry
    @Environment(\.widgetFamily) private var family

    /// The small widget has no room for "min" on every row, so the unit goes in the header.
    private var compact: Bool { family == .systemSmall }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.stationName)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if compact && !entry.departures.isEmpty {
                    Text("min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if entry.departures.isEmpty {
                Text("Ingen afgange")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(entry.departures.prefix(4).enumerated()), id: \.offset) { _, d in
                HStack(spacing: 6) {
                    WatchLineBadge(line: d.line, fontSize: 12)
                    Text(d.destination)
                        .font(.subheadline)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text("\(d.minutes(from: entry.date))\(compact ? "" : " min")")
                        .font(.subheadline.bold().monospacedDigit())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct TognuWidget: Widget {
    let kind: String = "TognuWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DepartureProvider()) { entry in
            TognuWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Departures")
        .description("Next trains at your favorite station.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct TognuWidgetBundle: WidgetBundle {
    var body: some Widget {
        TognuWidget()
    }
}
