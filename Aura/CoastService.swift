import AuraKit
import Foundation

/// Fetches the beach forecast and the coastal bulletin for the cards, cached on disk. Asked for only while
/// Today is on screen: never from a widget, the Watch or the background refresh. Neither needs a key.
enum CoastService {
    /// Both are written a couple of times a day.
    private static let ttl: TimeInterval = 3 * 60 * 60
    private static let prefix = "coast-"

    private static func beachKey(_ ine: String) -> String { "beach.\(ine)" }

    /// The beach last chosen in a town, or its first one.
    static func chosenBeach(among beaches: [Beach], ine: String) -> Beach? {
        let stored = UserDefaults.standard.string(forKey: beachKey(ine))
        return beaches.first { $0.id == stored } ?? beaches.first
    }

    static func choose(_ beach: Beach) {
        UserDefaults.standard.set(beach.id, forKey: beachKey(beach.ine))
    }

    static func forecast(_ beach: Beach, force: Bool = false) async -> BeachForecast? {
        await DiskCache.value("\(prefix)beach-\(beach.id).json", ttl: ttl, force: force) {
            try await AEMETWebClient().beachForecast(beach)
        }
    }

    static func bulletin(_ coast: Coast, force: Bool = false) async -> CoastalBulletin? {
        let bulletin = await DiskCache.value("\(prefix)sea-\(coast.rawValue).json", ttl: ttl, force: force) {
            try await AEMETWebClient().coastalBulletin(coast)
        }
        // A bulletin whose period is over says nothing about the sea now.
        return bulletin?.hasEnded() == false ? bulletin : nil
    }

    /// Delete files not refreshed for a week.
    static func pruneCache() {
        DiskCache.prune(prefix: prefix, olderThan: 7 * 24 * 60 * 60)
    }
}
