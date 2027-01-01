import AuraKit
import Foundation
import UIKit

/// Fetches AEMET's latest satellite picture of a channel, cached on disk by its hour. Like the radar service it's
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
    private static var lastAttempt: [SatelliteChannel: Date] = [:]

    private static let cachePrefix = "satellite-"

    private static var cacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    private static func cacheURL(_ channel: SatelliteChannel, time: Date) -> URL {
        cacheDirectory.appendingPathComponent(
            "\(cachePrefix)\(channel.rawValue)-\(Int(time.timeIntervalSince1970)).img")
    }

    /// The latest picture. Returns nil only when it cannot be fetched and nothing is cached: the card then
    /// simply doesn't appear. `force` (pull to refresh) skips the wait between attempts.
    static func frame(_ channel: SatelliteChannel, force: Bool = false) async -> Frame? {
        // The visible channel has nothing at night, so its last picture can be many hours back.
        let slots = channel == .visible
            ? SatelliteSlot.history(channel: channel).reversed()
            : SatelliteSlot.candidates(channel: channel)
        if let current = slots.first, let cached = cachedFrame(channel, time: current.time) { return cached }
        if !force, let last = lastAttempt[channel], Date().timeIntervalSince(last) < retryInterval,
           let cached = newestCachedFrame(channel) {
            return cached
        }
        lastAttempt[channel] = Date()

        let web = AEMETWebClient()
        for slot in slots {
            if let cached = cachedFrame(channel, time: slot.time) { return cached }
            do {
                let data = try await web.satelliteImage(slot)
                guard let image = UIImage(data: data) else { break }
                try? data.write(to: cacheURL(channel, time: slot.time))
                return Frame(image: image, time: slot.time)
            } catch AEMETWebClient.ClientError.http(404) {
                continue   // not published yet: try the hour before
            } catch {
                break      // offline or the website failing: asking for older hours would not help
            }
        }
        return newestCachedFrame(channel)
    }

    /// Delete pictures older than `maxAge` (default 24 h). Safe to call on launch.
    static func pruneCache(olderThan maxAge: TimeInterval = 24 * 60 * 60) {
        let cutoff = Date().addingTimeInterval(-maxAge)
        for channel in SatelliteChannel.allCases {
            for (url, time) in cachedPictures(channel) where time < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    // MARK: - Cache reads

    private static func cachedFrame(_ channel: SatelliteChannel, time: Date) -> Frame? {
        guard let data = try? Data(contentsOf: cacheURL(channel, time: time)), let image = UIImage(data: data) else { return nil }
        return Frame(image: image, time: time)
    }

    private static func cachedPictures(_ channel: SatelliteChannel) -> [(URL, Date)] {
        let prefix = "\(cachePrefix)\(channel.rawValue)-"
        let files = (try? FileManager.default.contentsOfDirectory(at: cacheDirectory,
                                                                  includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            let name = url.deletingPathExtension().lastPathComponent
            guard name.hasPrefix(prefix),
                  let seconds = TimeInterval(name.dropFirst(prefix.count)) else { return nil }
            return (url, Date(timeIntervalSince1970: seconds))
        }
    }

    /// The offline and fetch-failed fallback.
    private static func newestCachedFrame(_ channel: SatelliteChannel) -> Frame? {
        cachedPictures(channel).max { $0.1 < $1.1 }.flatMap { cachedFrame(channel, time: $0.1) }
    }
}
