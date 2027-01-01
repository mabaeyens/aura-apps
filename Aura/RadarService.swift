import AuraKit
import Foundation
import MapKit
import UIKit

/// Fetches the nearest radar's latest frame for a location, cached on disk with a 10-minute TTL (the cadence
/// AEMET republishes radar). Separate from the coalesced forecast refresh: it's lazy, only the "Hoy" screen
/// needs it, and its image bytes stay out of the App-Group snapshot. iOS only.
///
/// The frame comes from the AEMET website, which needs no key. It is a see-through layer, so it is drawn here
/// over an Apple Maps picture of the area around the radar. The OpenData regional image, which carries its
/// own map, is the fallback when there is a key.
enum RadarService {
    /// A fetched radar frame: the image bytes, the site name for the card, and the time it stands for.
    struct Frame {
        let data: Data
        let siteName: String
        let time: Date
        /// Drawn from the website's layer, which uses its own colour scale.
        var isWebsite = false
    }

    /// Radar republishes every ~10 minutes; don't re-fetch within that window.
    private static let ttl: TimeInterval = 10 * 60
    /// A radar whose newest frame is older than this is off the air.
    private static let offAir: TimeInterval = 60 * 60

    private static var cacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    private static func cacheURL(code: String) -> URL {
        cacheDirectory.appendingPathComponent("radar-\(code).img")
    }

    /// The nearest radar frame for `location`, served from a ≤10-min disk cache or fetched fresh. Returns nil
    /// when every source fails and nothing is cached: the radar card then simply doesn't appear.
    static func frame(for location: Location, force: Bool = false) async -> Frame? {
        let radars = WebRadar.covering(latitude: location.latitude, longitude: location.longitude)
        let site = RadarSite.nearest(toLatitude: location.latitude, longitude: location.longitude)
        let openDataURL = cacheURL(code: site.code)

        if !force, let cached = cachedWebsiteFrame(for: radars, maxAge: ttl) {
            return cached
        }
        if let fresh = try? await websiteFrame(for: radars) {
            return fresh
        }
        if let client = AEMETService.client(), let data = try? await client.radarRegional(site.code) {
            try? data.write(to: openDataURL)
            return Frame(data: data, siteName: site.name, time: Date())
        }
        // Offline: any stale frame beats none.
        return cachedWebsiteFrame(for: radars, maxAge: .infinity)
            ?? cachedFrame(at: openDataURL, site: site, maxAge: .infinity)
    }

    /// Delete radar frames left in the Caches directory that are older than `maxAge` (default 24 h).
    /// The live TTL is 10 minutes, so anything this old is dead weight; one file accumulates per radar
    /// site the user has ever been near. The OS already purges Caches under pressure — this just keeps
    /// it tidy between those. Safe to call on launch; silently ignores a missing directory.
    static func pruneCache(olderThan maxAge: TimeInterval = 24 * 60 * 60) {
        let cutoff = Date().addingTimeInterval(-maxAge)
        for file in cachedFiles(prefix: "radar-") {
            guard let modified = modificationDate(of: file), modified < cutoff else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: - Website frame

    private static func websiteFrame(for radars: [WebRadar]) async throws -> Frame? {
        let web = AEMETWebClient()
        let frames = try await web.radarFrames()
        let recent = Date().addingTimeInterval(-offAir)
        guard let radar = radars.first(where: { (frames[$0.code]?.time ?? .distantPast) > recent }),
              let ref = frames[radar.code] else { return nil }

        // The filename carries the measurement time; the file's date says when it was last confirmed newest.
        let url = cacheDirectory.appendingPathComponent(
            "radar-w-\(radar.code)-\(Int(ref.time.timeIntervalSince1970)).img")
        if let data = try? Data(contentsOf: url) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
            return Frame(data: data, siteName: radar.name, time: ref.time, isWebsite: true)
        }

        async let bounds = web.radarBounds(ref)
        async let layer = web.radarImage(ref)
        guard let data = try await composite(radar: radar, layer: layer, bounds: bounds) else { return nil }
        for old in cachedFiles(prefix: "radar-w-\(radar.code)-") { try? FileManager.default.removeItem(at: old) }
        try? data.write(to: url)
        return Frame(data: data, siteName: radar.name, time: ref.time, isWebsite: true)
    }

    /// The radar layer drawn over a dark map of the area it covers. The map request names the radar's
    /// position, never the user's.
    @MainActor
    private static func composite(radar: WebRadar, layer: Data, bounds: RadarBounds) async throws -> Data? {
        guard let overlay = FrameLoader.decode(layer, maxPixels: 1600, isRadarLayer: true) else { return nil }
        let centre = CLLocationCoordinate2D(latitude: radar.latitude, longitude: radar.longitude)
        let span = 2 * (WebRadar.rangeKm + 10) * 1000
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: centre, latitudinalMeters: span, longitudinalMeters: span)
        options.size = CGSize(width: 500, height: 500)
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = .dark
            traits.displayScale = 2
        }
        let map = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        map.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = map
        let snapshot = try await MKMapSnapshotter(options: options).start()

        // Map and layer are both Web Mercator, so two points of the map fix where the layer's corners go.
        let first = CLLocationCoordinate2D(latitude: radar.latitude + 1, longitude: radar.longitude - 1)
        let second = CLLocationCoordinate2D(latitude: radar.latitude - 1, longitude: radar.longitude + 1)
        let drawnFirst = snapshot.point(for: first), drawnSecond = snapshot.point(for: second)
        let mapFirst = MKMapPoint(first), mapSecond = MKMapPoint(second)
        let scaleX = (drawnSecond.x - drawnFirst.x) / (mapSecond.x - mapFirst.x)
        let scaleY = (drawnSecond.y - drawnFirst.y) / (mapSecond.y - mapFirst.y)
        func drawn(_ mapPoint: MKMapPoint) -> CGPoint {
            return CGPoint(x: drawnFirst.x + (mapPoint.x - mapFirst.x) * scaleX,
                           y: drawnFirst.y + (mapPoint.y - mapFirst.y) * scaleY)
        }
        func point(latitude: Double, longitude: Double) -> CGPoint {
            drawn(MKMapPoint(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)))
        }
        let ring = RadarRange.circle(of: radar).map(drawn)
        let topLeft = point(latitude: bounds.north, longitude: bounds.west)
        let bottomRight = point(latitude: bounds.south, longitude: bounds.east)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: options.size, format: format).image { _ in
            snapshot.image.draw(at: .zero)
            let circle = UIBezierPath()
            circle.move(to: ring[0])
            ring.dropFirst().forEach { circle.addLine(to: $0) }
            circle.close()
            let beyond = UIBezierPath(rect: CGRect(origin: .zero, size: options.size))
            beyond.append(circle)
            beyond.usesEvenOddFillRule = true
            RadarRange.shade.setFill()
            beyond.fill()
            RadarRange.rim.setStroke()
            circle.stroke()
            overlay.draw(in: CGRect(x: topLeft.x, y: topLeft.y,
                                    width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y),
                         blendMode: .normal, alpha: 0.85)
        }
        return image.jpegData(compressionQuality: 0.9)
    }

    // MARK: - Cache reads

    private static func cachedFiles(prefix: String) -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(at: cacheDirectory,
                                                                 includingPropertiesForKeys: [.contentModificationDateKey])
        return (files ?? []).filter { $0.lastPathComponent.hasPrefix(prefix) }
    }

    private static func modificationDate(of url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// The composed frame of the closest radar that has one on disk confirmed within `maxAge`.
    private static func cachedWebsiteFrame(for radars: [WebRadar], maxAge: TimeInterval) -> Frame? {
        for radar in radars {
            for url in cachedFiles(prefix: "radar-w-\(radar.code)-") {
                guard let checked = modificationDate(of: url), Date().timeIntervalSince(checked) < maxAge,
                      let seconds = url.deletingPathExtension().lastPathComponent.split(separator: "-").last,
                      let time = TimeInterval(seconds),
                      let data = try? Data(contentsOf: url) else { continue }
                return Frame(data: data, siteName: radar.name, time: Date(timeIntervalSince1970: time),
                             isWebsite: true)
            }
        }
        return nil
    }

    /// The cached OpenData frame at `url` if it exists and is younger than `maxAge`.
    private static func cachedFrame(at url: URL, site: RadarSite, maxAge: TimeInterval) -> Frame? {
        guard let modified = modificationDate(of: url), Date().timeIntervalSince(modified) < maxAge,
              let data = try? Data(contentsOf: url) else { return nil }
        return Frame(data: data, siteName: site.name, time: modified)
    }
}
