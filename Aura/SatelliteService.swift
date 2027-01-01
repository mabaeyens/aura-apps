import AuraKit
import Foundation
import UIKit

/// Fetches AEMET's latest infrared satellite picture, cached on disk by its hour. Like the radar service it's
/// lazy, app-process only, and its image bytes stay out of the App-Group snapshot. It comes from the website,
/// which needs no key.
@MainActor
enum SatelliteService {
    struct Frame {
        let image: UIImage
        /// When the picture was taken.
        let time: Date
    }

    /// The current hour's picture is published some way into the hour; until then, ask at most this often.
    private static let retryInterval: TimeInterval = 10 * 60
    private static var lastAttempt: Date?

    private static let cachePrefix = "satellite-"

    private static var cacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    private static func cacheURL(time: Date) -> URL {
        cacheDirectory.appendingPathComponent("\(cachePrefix)\(Int(time.timeIntervalSince1970)).img")
    }

    /// The latest picture. Returns nil only when it cannot be fetched and nothing is cached: the card then
    /// simply doesn't appear. `force` (pull to refresh) skips the wait between attempts.
    static func frame(force: Bool = false) async -> Frame? {
        let slots = SatelliteSlot.candidates()
        if let current = slots.first, let cached = cachedFrame(time: current.time) { return cached }
        if !force, let lastAttempt, Date().timeIntervalSince(lastAttempt) < retryInterval,
           let cached = newestCachedFrame() {
            return cached
        }
        lastAttempt = Date()

        let web = AEMETWebClient()
        for slot in slots {
            if let cached = cachedFrame(time: slot.time) { return cached }
            do {
                let data = try await web.satelliteImage(slot)
                guard let image = UIImage(data: data) else { break }
                try? data.write(to: cacheURL(time: slot.time))
                return Frame(image: image, time: slot.time)
            } catch AEMETWebClient.ClientError.http(404) {
                continue   // not published yet: try the hour before
            } catch {
                break      // offline or the website failing: asking for older hours would not help
            }
        }
        return newestCachedFrame()
    }

    /// Delete pictures older than `maxAge` (default 24 h). Safe to call on launch.
    static func pruneCache(olderThan maxAge: TimeInterval = 24 * 60 * 60) {
        let cutoff = Date().addingTimeInterval(-maxAge)
        for (url, time) in cachedPictures() where time < cutoff {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Cache reads

    private static func cachedFrame(time: Date) -> Frame? {
        guard let data = try? Data(contentsOf: cacheURL(time: time)), let image = UIImage(data: data) else { return nil }
        return Frame(image: image, time: time)
    }

    private static func cachedPictures() -> [(URL, Date)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: cacheDirectory,
                                                                  includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            let name = url.deletingPathExtension().lastPathComponent
            guard name.hasPrefix(cachePrefix),
                  let seconds = TimeInterval(name.dropFirst(cachePrefix.count)) else { return nil }
            return (url, Date(timeIntervalSince1970: seconds))
        }
    }

    /// The offline and fetch-failed fallback.
    private static func newestCachedFrame() -> Frame? {
        cachedPictures().max { $0.1 < $1.1 }.flatMap { cachedFrame(time: $0.1) }
    }
}
