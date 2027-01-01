import Foundation

/// The App Group cache the iPhone app writes and the widgets read. This is the seam in the
/// on-device-hub architecture: the app calls AEMET, normalizes to `WeatherSnapshot`s, and stores
/// them here; widgets (which can't reliably hit the network on their own schedule) render from
/// whatever this holds, falling back to the last known values when offline.
///
/// The App Group id must match the `com.apple.security.application-groups` entitlement on both the
/// app and the widget extension.
public enum SharedCache {
    /// Shared App Group identifier. Keep in sync with both targets' entitlements.
    public static let appGroupID = "group.com.mab.Aura"

    /// The App Group's shared user defaults, for small cross-process/cross-device state (e.g. which
    /// location the phone considers active, so the Watch can default to it). Nil if the group is missing.
    public static var groupDefaults: UserDefaults? { UserDefaults(suiteName: appGroupID) }

    /// Defaults key under which the phone-active INE is stored (written on each Watch sync, read by the
    /// Watch to default its shown location before the user overrides it).
    public static let activeINEKey = "AuraKit.activeINE"

    /// The INE the app currently considers active (the location on screen). A widget the user hasn't
    /// pinned to a specific place falls back to this, so an unconfigured glance follows the app instead
    /// of an arbitrary favourite. Written by the app on each load/location switch; read by the widgets.
    public static var activeINE: String? {
        get { groupDefaults?.string(forKey: activeINEKey) }
        set { groupDefaults?.set(newValue, forKey: activeINEKey) }
    }

    /// The location the **Watch** user forced with the wrist picker (empty/nil = follow the phone's
    /// active one). Kept in the App Group so the Watch's complication resolves the *same* place the Watch
    /// app shows — a plain `@AppStorage` lives in the app's own defaults, which the complication process
    /// can't see, so a forced pick left the complication tracking a different, stale location.
    public static let watchSelectedINEKey = "watch.selectedINE"
    public static var watchSelectedINE: String? {
        get { groupDefaults?.string(forKey: watchSelectedINEKey) }
        set { groupDefaults?.set(newValue, forKey: watchSelectedINEKey) }
    }

    /// The measurement time (`fint`) of the freshest record from the last successful national
    /// observation fetch (`/observacion/convencional/todas`). That product updates once per hour, so
    /// the refresh path uses this to hold the last-known feed until the next hourly reading is due
    /// instead of re-downloading every cycle. Nil until the first successful fetch (then fetch anyway).
    public static let lastObservationFintKey = "AuraKit.lastObservationFint"
    public static var lastObservationFint: Date? {
        get { groupDefaults?.object(forKey: lastObservationFintKey) as? Date }
        set {
            if let newValue { groupDefaults?.set(newValue, forKey: lastObservationFintKey) }
            else { groupDefaults?.removeObject(forKey: lastObservationFintKey) }
        }
    }

    /// The RSS publish time (`Última actualización`, ~30 min past the hour) from the observation RSS notifier at
    /// the last successful keyed observation fetch. Drives fetch cadence: the keyed `/observacion/convencional/
    /// todas` download fires only when the current RSS marker has advanced past this. A DIFFERENT clock from
    /// `lastObservationFint` (the reading's measurement time, top of the hour) and never compared against it —
    /// this one is compared RSS-to-RSS. Nil until the first successful fetch that read a marker.
    public static let lastObservationPublishedKey = "AuraKit.lastObservationPublished"
    public static var lastObservationPublished: Date? {
        get { groupDefaults?.object(forKey: lastObservationPublishedKey) as? Date }
        set {
            if let newValue { groupDefaults?.set(newValue, forKey: lastObservationPublishedKey) }
            else { groupDefaults?.removeObject(forKey: lastObservationPublishedKey) }
        }
    }

    /// What the user was last told about, per location: the aviso (`id|level`) and the bulletin text. The
    /// notification layer compares the *cache* against this baseline instead of a refresh's old-vs-new, so a
    /// change written by another process (a widget's refresh) is still noticed by the app's next pass, and a
    /// still-active aviso never re-notifies. Nil until the first evaluation for that location.
    public static func notifiedAlertKey(forINE ine: String) -> String? {
        groupDefaults?.string(forKey: "AuraKit.notified.alert.\(ine)")
    }
    public static func notifiedBulletin(forINE ine: String) -> String? {
        groupDefaults?.string(forKey: "AuraKit.notified.bulletin.\(ine)")
    }
    public static func setNotified(alertKey: String?, bulletin: String?, forINE ine: String) {
        for (key, value) in [("alert", alertKey), ("bulletin", bulletin)] {
            let full = "AuraKit.notified.\(key).\(ine)"
            if let value { groupDefaults?.set(value, forKey: full) } else { groupDefaults?.removeObject(forKey: full) }
        }
    }
    /// True once a baseline exists for the location (distinguishes "never evaluated" from "nothing to report").
    public static func hasNotifiedBaseline(forINE ine: String) -> Bool {
        groupDefaults?.object(forKey: "AuraKit.notified.seen.\(ine)") != nil
    }
    public static func markNotifiedBaseline(forINE ine: String) {
        groupDefaults?.set(true, forKey: "AuraKit.notified.seen.\(ine)")
    }

    /// Until when passive refreshes (widget reloads, background passes, foreground opens) should not touch
    /// AEMET: set after a 429 (short) or a rejected key (longer) so a rate-limited or revoked key isn't
    /// hammered on every hourly widget reload. A forced pull-to-refresh ignores it. Shared across the app and
    /// the widget extension through the App Group.
    public static let refreshBackoffUntilKey = "AuraKit.refreshBackoffUntil"
    public static var refreshBackoffUntil: Date? {
        get { groupDefaults?.object(forKey: refreshBackoffUntilKey) as? Date }
        set {
            // Any new backoff (or its clearing) voids the old reason; an auth rejection re-marks it via
            // `parkForRejectedKey(until:)`.
            groupDefaults?.removeObject(forKey: keyRejectedKey)
            if let newValue { groupDefaults?.set(newValue, forKey: refreshBackoffUntilKey) }
            else { groupDefaults?.removeObject(forKey: refreshBackoffUntilKey) }
        }
    }

    private static let forecastIssuedKey = "AuraKit.forecastIssued"

    /// When AEMET produced the web forecast last cached for a municipality, so an older copy served by a lagging
    /// cache never replaces it.
    public static func forecastIssued(forINE ine: String) -> Date? {
        (groupDefaults?.dictionary(forKey: forecastIssuedKey) as? [String: Date])?[ine]
    }

    public static func setForecastIssued(_ date: Date, forINE ine: String) {
        var all = (groupDefaults?.dictionary(forKey: forecastIssuedKey) as? [String: Date]) ?? [:]
        all[ine] = date
        groupDefaults?.set(all, forKey: forecastIssuedKey)
    }

    private static let keyRejectedKey = "AuraKit.keyRejected"

    /// True while the current backoff was earned by AEMET rejecting the key (401/403, "expirado"), as
    /// opposed to a rate limit. Lets the UI keep saying "your key is the problem" across launches, when a
    /// parked refresh returns no error of its own.
    public static var keyRejected: Bool {
        guard let until = refreshBackoffUntil, until > Date() else { return false }
        return groupDefaults?.bool(forKey: keyRejectedKey) ?? false
    }

    /// Park passive refreshes because AEMET rejected the key, and remember that that is why.
    public static func parkForRejectedKey(until: Date) {
        refreshBackoffUntil = until
        groupDefaults?.set(true, forKey: keyRejectedKey)
    }

    /// The `updated` stamp of the primary snapshot last pushed to the Watch. A widget refresh writes newer
    /// data without the app seeing `didUpdate`; comparing against this lets the app's next pass push it.
    public static let lastWatchPushedUpdatedKey = "AuraKit.lastWatchPushedUpdated"
    public static var lastWatchPushedUpdated: Date? {
        get { groupDefaults?.object(forKey: lastWatchPushedUpdatedKey) as? Date }
        set {
            if let newValue { groupDefaults?.set(newValue, forKey: lastWatchPushedUpdatedKey) }
            else { groupDefaults?.removeObject(forKey: lastWatchPushedUpdatedKey) }
        }
    }

    /// When the surface analysis chart was last successfully fetched. The chart is reissued every ~12h
    /// (00/12 UTC), so `SurfaceAnalysisService` re-fetches only when this marker is older than 12h (or the
    /// disk cache is empty), keeping the AEMET request budget flat across repeated app opens. App-process
    /// only — the widget never fetches this heavy image. Nil until the first successful fetch.
    public static let lastSurfaceAnalysisFetchKey = "AuraKit.lastSurfaceAnalysisFetch"
    public static var lastSurfaceAnalysisFetch: Date? {
        get { groupDefaults?.object(forKey: lastSurfaceAnalysisFetchKey) as? Date }
        set {
            if let newValue { groupDefaults?.set(newValue, forKey: lastSurfaceAnalysisFetchKey) }
            else { groupDefaults?.removeObject(forKey: lastSurfaceAnalysisFetchKey) }
        }
    }

    /// The App Group container itself, for anything that needs a file rather than a defaults key (the
    /// snapshot cache below, and `CrossProcessRefreshLock`'s lock file).
    static var groupContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    private static var fileURL: URL? {
        groupContainerURL?.appendingPathComponent("snapshots.json")
    }

    /// Serializes the cache's file access within this process so the read-modify-write in `upsert`/`prune`
    /// can't interleave with another task's read or write and lose an update. Recursive so the mutating
    /// paths can call `read`/`write` while already holding it. Cross-process safety comes from the atomic
    /// write (a rename, so a reader in another process sees the whole old file or the whole new one) *plus*
    /// `CrossProcessRefreshLock`, which keeps the app and the widget extension from ever being inside a
    /// refresh — and so inside a read-modify-write here — at the same time; without it, the widget's own
    /// `refreshIfStale` self-heal is a second writer that can race the app's.
    private static let lock = NSRecursiveLock()
    private static func sync<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    /// All cached snapshots, newest write wins per location. Empty if nothing has been cached yet.
    public static func read() -> [WeatherSnapshot] {
        sync {
            guard let url = fileURL, let data = try? Data(contentsOf: url) else { return [] }
            return (try? decoder.decode([WeatherSnapshot].self, from: data)) ?? []
        }
    }

    /// The cached snapshot for one municipality, if present.
    public static func snapshot(forINE ine: String) -> WeatherSnapshot? {
        read().first { $0.ine == ine }
    }

    /// The snapshot to show for a preferred location, with the app-wide fallback the Watch app and the
    /// widgets both use: the caller's pick if it still has data, else the phone's active location, else the
    /// first cached entry. Reads the cache once. A nil or empty `preferredINE` skips straight to the active
    /// location (an unpinned widget, or the Watch before the user forces a place).
    public static func resolve(preferredINE: String?) -> WeatherSnapshot? {
        complicationPick(from: read(), selectedINE: preferredINE, activeINE: activeINE)
    }

    /// The complication's pick from an already-read cache: the wrist's forced place, then the phone's active
    /// place, then the first entry. When the forced place has no current-hour data at `now` (its hourly feed
    /// failed or lapsed in the background) and the phone's active place does, the active place wins, so the
    /// face shows real numbers instead of blanks. A forced place with no better alternative is kept as is.
    public static func complicationPick(from all: [WeatherSnapshot], selectedINE: String?, activeINE: String?,
                                        now: Date = Date()) -> WeatherSnapshot? {
        let active = activeINE.flatMap { ine in all.first { $0.ine == ine } }
        if let sel = selectedINE, !sel.isEmpty, let forced = all.first(where: { $0.ine == sel }) {
            if !forced.resolved(at: now).hasCurrentHourData,
               let active, active.ine != forced.ine, active.resolved(at: now).hasCurrentHourData {
                return active
            }
            return forced
        }
        return active ?? all.first
    }

    /// Replace all cached snapshots.
    public static func write(_ snapshots: [WeatherSnapshot]) {
        sync {
            guard let url = fileURL, let data = try? encoder.encode(snapshots) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Insert or update the snapshot for its location, leaving the others untouched. Read and write are
    /// held under the same lock so two concurrent upserts can't each read the old file and clobber the other.
    public static func upsert(_ snapshot: WeatherSnapshot) {
        sync {
            var all = read().filter { $0.ine != snapshot.ine }
            all.append(snapshot)
            write(all)
        }
    }

    /// Trim the cache so it can't grow without bound as favourites come and go. Drops any snapshot
    /// older than `maxAge`; when `keepINEs` is given, also drops any location no longer in that set
    /// (a favourite the user removed); then caps the store to the `maxCount` most-recently-updated
    /// entries as a final safety net. Cheap enough to call on every launch/refresh — it only rewrites
    /// the file when it actually removed something.
    public static func prune(keepINEs: Set<String>? = nil,
                             maxAge: TimeInterval = 30 * 24 * 60 * 60,
                             maxCount: Int = 24) {
        sync {
            let now = Date()
            var all = read()
            let before = all.count

            all = all.filter { snapshot in
                if now.timeIntervalSince(snapshot.updated) >= maxAge { return false }
                if let keep = keepINEs, !keep.contains(snapshot.ine) { return false }
                return true
            }
            if all.count > maxCount {
                all = Array(all.sorted { $0.updated > $1.updated }.prefix(maxCount))
            }
            if all.count != before { write(all) }
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
