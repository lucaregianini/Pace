import SwiftUI
import MapKit

/// Static map image with the route drawn on top, cached in memory and on disk.
enum SnapshotRenderer {
    @MainActor private static let memory = NSCache<NSString, UIImage>()

    private static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        // Versioned so a palette change re-renders routes; the old folder is removed.
        for old in ["snapshots", "snapshots-v2"] {
            try? FileManager.default.removeItem(at: base.appendingPathComponent(old, isDirectory: true))
        }
        let url = base.appendingPathComponent("snapshots-v3", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    static func cached(_ key: String) -> UIImage? {
        if let img = memory.object(forKey: key as NSString) { return img }
        let url = directory.appendingPathComponent("\(key).png")
        if let data = try? Data(contentsOf: url), let img = UIImage(data: data, scale: UIScreen.main.scale) {
            memory.setObject(img, forKey: key as NSString)
            return img
        }
        return nil
    }

    @MainActor
    static func render(coords: [CLLocationCoordinate2D], size: CGSize, dark: Bool, key: String) async -> UIImage? {
        if let img = cached(key) { return img }
        guard coords.count > 1, size.width > 10, size.height > 10 else { return nil }
        let options = MKMapSnapshotter.Options()
        options.region = Geo.region(for: coords, padding: 1.35, aspect: size.width / size.height)
        options.size = size
        options.traitCollection = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        // Muted in dark mode, like the live maps: calmer behind the route and the glass on top.
        let style = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: dark ? .muted : .default)
        style.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = style
        let snapshotter = MKMapSnapshotter(options: options)
        guard let snap = try? await snapshotter.start() else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = snap.image.scale
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            snap.image.draw(at: .zero)
            let path = UIBezierPath()
            for (i, c) in coords.enumerated() {
                let p = snap.point(for: c)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            UIColor.white.withAlphaComponent(dark ? 0.25 : 0.85).setStroke()
            path.lineWidth = 6
            path.stroke()
            UIColor(Color.brand).setStroke()
            path.lineWidth = 3.2
            path.stroke()

            func dot(_ c: CLLocationCoordinate2D, _ color: UIColor) {
                let p = snap.point(for: c)
                let r: CGFloat = 5
                let circle = UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                UIColor.white.setFill(); circle.fill()
                let inner = UIBezierPath(ovalIn: CGRect(x: p.x - r + 1.8, y: p.y - r + 1.8, width: 2 * r - 3.6, height: 2 * r - 3.6))
                color.setFill(); inner.fill()
            }
            dot(coords.last!, .systemRed)
            dot(coords.first!, .systemGreen)
        }
        memory.setObject(image, forKey: key as NSString)
        if let data = image.pngData() {
            let url = directory.appendingPathComponent("\(key).png")
            Task.detached(priority: .background) { try? data.write(to: url) }
        }
        return image
    }
}

struct RouteSnapshotView: View {
    let id: UUID
    let track: [TrackPoint]
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let key = "\(id.uuidString)-\(scheme == .dark ? "d" : "l")-\(Int(size.width))x\(Int(size.height))"
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .transition(.opacity)
                } else {
                    Rectangle().fill(Color(.tertiarySystemFill))
                    RouteShape(points: track.map { .init(lat: $0.lat, lon: $0.lon) })
                        .stroke(Color.brand.opacity(0.5), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .padding(24)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .task(id: key) {
                if let c = SnapshotRenderer.cached(key) { image = c; return }
                let coords = track.map(\.coordinate)
                let img = await SnapshotRenderer.render(coords: coords, size: size, dark: scheme == .dark, key: key)
                withAnimation(.easeOut(duration: 0.25)) { image = img }
            }
        }
    }
}
