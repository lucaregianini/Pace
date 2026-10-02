#if DEBUG
import SwiftUI
import WidgetKit

/// Debug-only: renders every widget family at real size (launch with `-widgetGallery`).
struct WidgetGallery: View {
    var body: some View {
        let entry = SnapshotEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .placeholder)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    system(WeekWidgetView(entry: entry, familyOverride: .systemSmall), w: 170)
                    system(LastActivityWidgetView(entry: entry, familyOverride: .systemSmall), w: 170)
                }
                system(WeekWidgetView(entry: entry, familyOverride: .systemMedium), w: 356)
                system(LastActivityWidgetView(entry: entry, familyOverride: .systemMedium), w: 356)
                HStack(spacing: 16) {
                    system(StatusWidgetView(entry: entry, familyOverride: .systemSmall), w: 170)
                    VStack(spacing: 10) {
                        accessory(WeekWidgetView(entry: entry, familyOverride: .accessoryCircular), w: 72, h: 72)
                        accessory(WeekWidgetView(entry: entry, familyOverride: .accessoryInline), w: 170, h: 24)
                    }
                }
                accessory(WeekWidgetView(entry: entry, familyOverride: .accessoryRectangular), w: 172, h: 76)
                accessory(LastActivityWidgetView(entry: entry, familyOverride: .accessoryRectangular), w: 172, h: 76)
                accessory(StatusWidgetView(entry: entry, familyOverride: .accessoryRectangular), w: 172, h: 76)
            }
            .padding(16)
        }
        .background(LinearGradient(colors: [.teal, .blue], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private func system<V: View>(_ v: V, w: CGFloat) -> some View {
        v.padding(16)
            .frame(width: w, height: 170)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func accessory<V: View>(_ v: V, w: CGFloat, h: CGFloat) -> some View {
        v.frame(width: w, height: h)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .padding(6)
            .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }
}
#endif
