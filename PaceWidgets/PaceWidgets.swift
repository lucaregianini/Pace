import WidgetKit
import SwiftUI
import AppIntents


// MARK: Timeline

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: WidgetSnapshot.load() ?? (context.isPreview ? .placeholder : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        // The app reloads timelines whenever it syncs; refresh hourly so "today" stays correct.
        let snapshot = WidgetSnapshot.load()
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86400))
        let entries = [SnapshotEntry(date: .now, snapshot: snapshot), SnapshotEntry(date: midnight, snapshot: snapshot)]
        completion(Timeline(entries: entries, policy: .after(min(midnight, .now.addingTimeInterval(3600)))))
    }
}

// MARK: This Week

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PaceWeek", provider: SnapshotProvider()) { entry in
            WeekWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "pace://home"))
        }
        .configurationDisplayName("This Week")
        .description("Distance, time and daily training for the current week.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: Last Activity

struct LastActivityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PaceLastActivity", provider: SnapshotProvider()) { entry in
            LastActivityWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.snapshot?.last.flatMap { URL(string: "pace://activity/\($0.id.uuidString)") })
        }
        .configurationDisplayName("Last Workout")
        .description("Your most recent workout with its route.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

// MARK: Training Status

struct StatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PaceStatus", provider: SnapshotProvider()) { entry in
            StatusWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "pace://training"))
        }
        .configurationDisplayName("Training Status")
        .description("Fitness, fatigue and form at a glance.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

// MARK: Control Center

struct OpenPaceControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.lucar.Pace.open") {
            ControlWidgetButton(action: OpenPaceIntent()) {
                Label("Pace", systemImage: "figure.run")
            }
        }
        .displayName("Open Pace")
        .description("Jump straight into your activities.")
    }
}

@main
struct PaceWidgetBundle: WidgetBundle {
    var body: some Widget {
        WeekWidget()
        LastActivityWidget()
        StatusWidget()
        OpenPaceControl()
    }
}

#Preview(as: .systemMedium) {
    WeekWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .placeholder)
}
