import AuraKit
import Foundation
import UIKit

/// Fetches AEMET's surface chart (isobars, pressure centres, fronts), cached on disk. Like the radar service
/// it's lazy, app-process only, and its image bytes stay out of the App-Group snapshot.
///
/// The website, which needs no key, has one run a day: the 12 UTC analysis and its forecast for 00 UTC (see
/// `SurfaceChart`). The OpenData analysis is the fallback when there is a key. Its GIF is stored rotated 90°
/// counter-clockwise, so a portrait image is turned once here. Cache files are named by valid time.
enum SurfaceAnalysisService {
    /// A decoded surface map: the upright landscape image and the time it is valid for.
    struct Frame {
        let image: UIImage
        let issue: Date
        /// The 12-hour forecast for that time, not an analysis of it.
        var isForecast = false
    }

    /// Today's analysis appears a couple of hours after 12 UTC; until then, ask at most this often.
    private static let retryInterval: TimeInterval = 30 * 60

    private static let cachePrefix = "surface-"
    private static let forecastSuffix = "-f"

    private static func cacheURL(slot: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("\(cachePrefix)\(slot).img")
    }

    private static func cacheURL(for chart: SurfaceChart) -> URL {
        cacheURL(slot: slotString(chart.validTime) + (chart.isForecast ? forecastSuffix : ""))
    }

    private static func loadFrame(for chart: SurfaceChart) -> Frame? {
        loadFrame(at: cacheURL(for: chart), issue: chart.validTime, isForecast: chart.isForecast)
    }

    /// The latest surface map. Returns nil only when every source fails and nothing is cached: the card then
    /// simply doesn't appear. `force` skips the wait between attempts.
    static func frame(force: Bool = false) async -> Frame? {
        let charts = SurfaceChart.candidates()
        if let best = charts.first, let cached = loadFrame(for: best) { return cached }
        if !force,
           let last = SharedCache.lastSurfaceAnalysisFetch,
           Date().timeIntervalSince(last) < retryInterval,
           let cached = newestCachedFrame() {
            return cached
        }
        SharedCache.lastSurfaceAnalysisFetch = Date()

        let web = AEMETWebClient()
        for chart in charts {
            if let cached = loadFrame(for: chart) { return cached }
            if let data = try? await web.surfaceChart(chart), let image = decode(data) {
                try? data.write(to: cacheURL(for: chart))       // cache the raw bytes
                return Frame(image: image, issue: chart.validTime, isForecast: chart.isForecast)
            }
        }
        if let client = AEMETService.client(), let data = try? await client.surfaceAnalysis(),
           let image = decode(data) {
            let issue = nominalIssue()
            try? data.write(to: cacheURL(slot: slotString(issue)))
            return Frame(image: image, issue: issue)
        }
        return newestCachedFrame()   // offline: any stale map beats none
    }

    /// Delete surface maps left in the Caches directory that are older than `maxAge` (default 3 days).
    /// The live TTL is 12 h and only the latest is shown, so older slots are dead weight; the OS purges
    /// Caches under pressure anyway. Safe to call on launch; silently ignores a missing directory.
    static func pruneCache(olderThan maxAge: TimeInterval = 3 * 24 * 60 * 60) {
        let fm = FileManager.default
        let dir = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        guard let files = try? fm.contentsOfDirectory(at: dir,
                                                      includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-maxAge)
        for file in files where file.lastPathComponent.hasPrefix(cachePrefix) {
            guard let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                  modified < cutoff else { continue }
            try? fm.removeItem(at: file)
        }
    }

    // MARK: - Cache reads

    /// Decode the raw bytes cached at `url`, tagged with `issue`. Nil if absent or undecodable.
    private static func loadFrame(at url: URL, issue: Date, isForecast: Bool) -> Frame? {
        guard let data = try? Data(contentsOf: url), let image = decode(data) else { return nil }
        return Frame(image: image, issue: issue, isForecast: isForecast)
    }

    /// The cached map with the latest valid time, the offline and fetch-failed fallback.
    private static func newestCachedFrame() -> Frame? {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let maps = files.compactMap { url -> (URL, Date)? in issue(fromSlotFile: url).map { (url, $0) } }
        guard let (url, issue) = maps.max(by: { $0.1 < $1.1 }) else { return nil }
        let isForecast = url.deletingPathExtension().lastPathComponent.hasSuffix(forecastSuffix)
        return loadFrame(at: url, issue: issue, isForecast: isForecast)
    }

    // MARK: - Decode + rotate

    /// `UIImage(data:)` decodes the single-frame GIF. A portrait one is OpenData's, shipped on its side.
    private static func decode(_ data: Data) -> UIImage? {
        guard let raw = UIImage(data: data) else { return nil }
        return raw.size.height > raw.size.width ? rotatedClockwise(raw) : raw
    }

    /// Redraw `image` rotated 90° clockwise into a new bitmap with width and height swapped. Rendered at
    /// scale 1 to keep the source's pixel dimensions (no Retina upscale of a ~2000×1400 chart). In
    /// UIGraphicsImageRenderer's flipped (y-down) space a positive angle rotates clockwise; if a device
    /// check ever shows the map mirrored or upside down, flip the sign of the angle.
    private static func rotatedClockwise(_ image: UIImage) -> UIImage {
        let size = image.size
        let rotatedSize = CGSize(width: size.height, height: size.width)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: rotatedSize, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            cg.translateBy(x: rotatedSize.width / 2, y: rotatedSize.height / 2)
            cg.rotate(by: .pi / 2)
            image.draw(in: CGRect(x: -size.width / 2, y: -size.height / 2,
                                  width: size.width, height: size.height))
        }
    }

    // MARK: - Issue slot helpers

    private static let utcCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        return cal
    }()

    private static let slotFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = utcCalendar
        f.timeZone = utcCalendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMddHH"
        return f
    }()

    /// The most recent nominal issue boundary (00 or 12 UTC) at or before `date`. The API envelope
    /// doesn't cleanly expose the real issue time, so the freshness line is anchored to this slot.
    private static func nominalIssue(at date: Date = Date()) -> Date {
        let comps = utcCalendar.dateComponents([.year, .month, .day, .hour], from: date)
        var slot = DateComponents()
        slot.year = comps.year; slot.month = comps.month; slot.day = comps.day
        slot.hour = (comps.hour ?? 0) >= 12 ? 12 : 0
        slot.minute = 0; slot.second = 0
        return utcCalendar.date(from: slot) ?? date
    }

    private static func slotString(_ date: Date) -> String { slotFormatter.string(from: date) }

    /// Recover the issue date encoded in a `surface-YYYYMMDDHH.img` filename.
    private static func issue(fromSlotFile url: URL) -> Date? {
        let name = url.deletingPathExtension().lastPathComponent
        guard name.hasPrefix(cachePrefix) else { return nil }
        var slot = String(name.dropFirst(cachePrefix.count))
        if slot.hasSuffix(forecastSuffix) { slot.removeLast(forecastSuffix.count) }
        return slotFormatter.date(from: slot)
    }
}
