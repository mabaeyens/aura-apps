import AuraKit
import Foundation

/// Fetches AEMET's national text forecast (today, the next two days and the medium range) from its website,
/// with no API key, falling back to OpenData for a key holder. Cached on disk per
/// range with a 6-hour TTL — the cadence AEMET reissues them (~4x/day). Only `today()` is pulled on the
/// refresh path; the sheet pulls the other three lazily on first open. The text stays out of the App-Group
/// snapshot, like radar and surface, and each range is a small fixed-name JSON file, so nothing accumulates.
///
/// The website is asked for a date, so a cached day is only reused while it is still the day it claims to be.
/// OpenData names its products relative to their issue day instead, and its `hoy` is re-issued only on
/// significant intraday change, so on that path a stale `hoy` gives way to `manana`.
enum NationalTextService {
    /// AEMET reissues these ~4x/day; don't re-fetch a range inside this window.
    private static let ttl: TimeInterval = 6 * 60 * 60

    private static let cachePrefix = "national-"

    private static func cacheURL(_ slot: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("\(cachePrefix)\(slot).json")
    }

    private static func slot(for day: NationalDay) -> String {
        switch day {
        case .hoy:          return "hoy"
        case .manana:       return "manana"
        case .pasadoManana: return "pasadomanana"
        }
    }

    // MARK: - Card (today)

    /// Today's national bulletin for the card. Nil only when nothing can be fetched and nothing cached covers
    /// today, so the card simply doesn't appear.
    static func today(force: Bool = false) async -> ForecastBulletin? {
        if let today = await bulletin(.hoy, force: force) { return today }
        // Offline: yesterday's "tomorrow" is today.
        return anyCached(at: cacheURL(slot(for: .manana)))
            .flatMap { decode(ForecastBulletin.self, $0) }
            .flatMap { covers($0, date(daysAhead: 0)) ? $0 : nil }
    }

    // MARK: - Sheet ranges (lazy, each independently cached)

    /// A day horizon (hoy / manana / pasadomanana), served from disk inside the 6-h window, else fetched.
    /// Offline or on failure, falls back to the cached copy of that range if it is still for the right day.
    static func bulletin(_ day: NationalDay, force: Bool = false) async -> ForecastBulletin? {
        let url = cacheURL(slot(for: day))
        let target = date(daysAhead: daysAhead(day))
        func cached(_ data: Data?) -> ForecastBulletin? {
            data.flatMap { decode(ForecastBulletin.self, $0) }.flatMap { covers($0, target) ? $0 : nil }
        }
        if !force, let fresh = cached(freshCached(at: url)) { return fresh }

        var fetched = try? await AEMETWebClient().nacionalBulletin(on: target)
        if fetched == nil, let client = AEMETService.client() {
            fetched = await openData(day, client: client)
        }
        guard let fetched else { return cached(anyCached(at: url)) }
        try? encode(fetched)?.write(to: url)
        return fetched
    }

    /// The medium-range forecast (per-day blocks), gated and cached like the day ranges.
    static func medioplazo(force: Bool = false) async -> MedioplazoForecast? {
        let url = cacheURL("medioplazo")
        if !force, let data = freshCached(at: url), let cached = decode(MedioplazoForecast.self, data) {
            return cached
        }
        var fetched = try? await AEMETWebClient().nacionalMedioplazo()
        if fetched == nil, let client = AEMETService.client() {
            fetched = try? await client.nacionalMedioplazo()
        }
        guard let fetched else {
            return anyCached(at: url).flatMap { decode(MedioplazoForecast.self, $0) }
        }
        try? encode(fetched)?.write(to: url)
        return fetched
    }

    private static func openData(_ day: NationalDay, client: AEMETClient) async -> ForecastBulletin? {
        let bulletin = try? await client.nacionalBulletin(day)
        guard day == .hoy else { return bulletin }
        if let bulletin, covers(bulletin, date(daysAhead: 0)) { return bulletin }
        return try? await client.nacionalBulletin(.manana)
    }

    // MARK: - Helpers

    private static let madrid = TimeZone(identifier: "Europe/Madrid") ?? .current

    private static func daysAhead(_ day: NationalDay) -> Int {
        switch day {
        case .hoy:          return 0
        case .manana:       return 1
        case .pasadoManana: return 2
        }
    }

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = madrid
        return calendar
    }

    private static func date(daysAhead: Int) -> Date {
        calendar.date(byAdding: .day, value: daysAhead, to: Date()) ?? Date()
    }

    /// True when the bulletin is for the day `date` falls on, in Spanish peninsular civil time (the clock AEMET
    /// stamps its bulletins in).
    private static func covers(_ bulletin: ForecastBulletin, _ date: Date) -> Bool {
        guard let validez = bulletin.validezInicio else { return false }
        return calendar.isDate(validez, inSameDayAs: date)
    }

    /// The cached bytes at `url` when the file is younger than the TTL, else nil (a re-fetch is due).
    private static func freshCached(at url: URL) -> Data? {
        guard let modified = modificationDate(of: url),
              Date().timeIntervalSince(modified) < ttl else { return nil }
        return try? Data(contentsOf: url)
    }

    /// The cached bytes at `url` whatever their age — the offline / fetch-failed fallback.
    private static func anyCached(at url: URL) -> Data? {
        try? Data(contentsOf: url)
    }

    private static func modificationDate(of url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private static func encode<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder().encode(value)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data) -> T? {
        try? JSONDecoder().decode(type, from: data)
    }
}
