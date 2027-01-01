import Foundation
import os

/// The one fetch → normalize → cache path, shared by the app and the widget extension.
///
/// This is the body that used to live inside `AEMETService.performRefresh`, lifted into AuraKit so the
/// widget's timeline provider can reuse it verbatim instead of growing a second implementation that
/// could resolve differently (the spec's hard rule: one fetch path, one cache). Everything it touches
/// — `AEMETClient`, `SharedCache`, `MitecoAirQuality`, `WeatherSnapshot.make`, the avisos/UV/bulletin
/// feeds — already lives in AuraKit. The two app-only side effects that used to run inline do **not**:
/// posting a local notification and pushing to the Watch both depend on app-target types
/// (`NotificationManager`, and `WCSession`, which is unavailable in an extension). So the core no longer
/// performs them — it returns a `RefreshOutcome` describing what changed, and each caller applies its own
/// side effects: the app fires notifications, reloads widgets and syncs the Watch; the widget simply
/// reads the freshened cache for its timeline.
public enum AuraRefreshCore {
    /// One location's before/after, so a caller can decide whether to notify. `old` is the snapshot that
    /// was cached before this refresh (read before the upsert), `new` is what we computed for it.
    public struct RefreshEvent: Sendable {
        public let old: WeatherSnapshot?
        public let new: WeatherSnapshot
        public let isPrimary: Bool
    }

    /// The result of a refresh, so callers can apply side effects without re-deriving anything.
    /// `didUpdate` mirrors the old `performRefresh` flag: at least one location was processed and the
    /// widgets/Watch should be refreshed. `errorMessage` is the first Spanish error worth showing, or nil.
    public struct RefreshOutcome: Sendable {
        public let events: [RefreshEvent]
        public let didUpdate: Bool
        public let errorMessage: String?

        static let noop = RefreshOutcome(events: [], didUpdate: false, errorMessage: nil)
    }

    /// A client built from the Keychain key, or nil if no key has been entered yet. Both the app and the
    /// widget build their client here so there is one definition of "how Aura talks to AEMET".
    public static func makeClient() -> AEMETClient? {
        guard let key = AuraKeychain.apiKey(), !key.isEmpty else { return nil }
        return AEMETClient(apiKey: key)
    }

    /// The refresh gate, made a pure function so it can be tested and so the app and the widget agree on
    /// exactly when a location is worth a network call. A location is stale — and so worth refetching —
    /// when its cached snapshot is absent, older than the one-hour rate-limit window, or was written by a
    /// build from before the daily sky/wind fields existed (every day decodes with `sky == nil`, which is
    /// why such a cache rendered every day as a generic cloud until the next refresh). This is the "lead
    /// with cache" rule the widget must honour so app and widget never diverge and never double-pull.
    public static let staleWindow: TimeInterval = 3600

    public static func isStale(_ existing: WeatherSnapshot?, now: Date = Date()) -> Bool {
        guard let existing else { return true }
        if now.timeIntervalSince(existing.updated) >= staleWindow { return true }
        // A snapshot with no hourly strip is "thin": the hourly fetch failed or returned nothing when it was
        // built, so it carries no current-hour data to resolve a hero or a next-hours card from. Treat it as
        // stale every time rather than let the one-hour age gate freeze it in — this is what left a once-thin
        // Madrid stuck showing "—" on passive loads and location switches (only a forced pull-to-refresh,
        // which bypasses this gate, could recover it) while other places, fetched when the hourly feed was
        // healthy, stayed fine. Refetching a thin snapshot on every load is what lets it self-heal.
        if existing.hours.isEmpty { return true }
        if !existing.days.isEmpty, existing.days.allSatisfy({ $0.sky == nil }) { return true }
        return false
    }

    /// The observation TTL: an hourly cadence plus a ~30-minute publish-lag margin. Used both as the fint-based
    /// fallback when the RSS marker is unreadable, and as the historical heuristic it replaced.
    public static let observationTTL: TimeInterval = 90 * 60

    /// The fint-based TTL gate (the fallback path). A location's national observation feed is due when there is
    /// no stored anchor (first fetch), on a `force`, or once `now` reaches `anchor + observationTTL`. The anchor
    /// is clamped to `now` so a corrupt future-dated `fint` can suppress a fetch for at most the margin window,
    /// never indefinitely. Pure, so it is unit-tested directly (mirrors aura-android's `observationDue`).
    public static func observationDue(anchor: Date?, now: Date, force: Bool) -> Bool {
        if force { return true }
        guard let anchor else { return true }
        let clamped = min(anchor, now)
        return now >= clamped.addingTimeInterval(observationTTL)
    }

    /// Whether the national observation feed is due, decided by AEMET's own publish marker rather than a timer.
    /// `rssMarker` is the newest publish time read from the keyless observation RSS this cycle (nil when the RSS
    /// was unreachable or unparseable, or when skipped on a `force`/single-location pass); `storedPublished` is
    /// the marker from the last successful keyed fetch. A `force` refresh always fetches. Otherwise, when the
    /// RSS marker is available, fetch only when it has advanced past `storedPublished` (a nil stored marker —
    /// first ever fetch — fetches), so a cycle where AEMET has published nothing new makes zero keyed calls.
    /// When the RSS is unreachable, fall back to the fint-based TTL (`observationDue` on `storedFint`) so the
    /// gate degrades gracefully.
    ///
    /// `storedPublished` and `storedFint` are two different clocks (publish time ~30 min past the hour vs the
    /// observation `fint` at the top of the hour) and are never compared against each other; the marker path
    /// uses only the former, the fallback only the latter. Pure, so it is unit-tested directly (mirrors
    /// aura-android's `observationDueFromMarker`).
    public static func observationDueFromMarker(storedPublished: Date?, rssMarker: Date?,
                                                storedFint: Date?, now: Date, force: Bool) -> Bool {
        if force { return true }
        if let rssMarker {
            guard let storedPublished else { return true }
            return rssMarker > storedPublished
        }
        return observationDue(anchor: storedFint, now: now, force: false)
    }

    /// Refresh and cache a snapshot for every stale location, returning what changed. Prunes the cache to
    /// the current favourites first (even when there is no key, so removed places are cleaned up), then —
    /// unless `force` — skips locations cached within the last hour to stay under AEMET's rate limit.
    /// `onlyINE`, when set, scopes the *fetch* to that one location while still pruning the whole list.
    ///
    /// Does no widget reload, no Watch push and no notification — see the type note. The caller owns those.
    ///
    /// Wrapped in `CrossProcessRefreshLock`: the app and the widget extension are separate processes that
    /// can both be woken by iOS in the same instant (confirmed on-device), and without this a widget's
    /// `refreshIfStale` self-heal and the app's `BGAppRefreshTask` would independently hit AEMET at once and
    /// trip its rate limit. A caller that loses the race gets `.noop` back — never `force`'s error message —
    /// since the winner's own reload is what will actually update things.
    ///
    /// Forecast, UV, warnings and bulletin come from the keyless web files, so a refresh works with no API key.
    /// OpenData is used only with a key: for the station readings, and as a fallback when a web file fails.
    ///
    /// `lean` is for the Watch: it fetches only the place's forecast and warnings, and leaves out the station
    /// feed, the bulletin and air quality, which are the bulk of a full pass.
    public static func refresh(locations: [Location], force: Bool = false,
                               onlyINE: String? = nil, lean: Bool = false) async -> RefreshOutcome {
        await CrossProcessRefreshLock.tryRun(force: force) {
            await performRefresh(locations: locations, force: force, onlyINE: onlyINE, lean: lean)
        } ?? .noop
    }

    /// How old a cached snapshot may be and still lend its UV or air quality to this pass.
    private static let leanReuseWindow: TimeInterval = 6 * 3600

    /// The longest an OpenData request may hold up a pass. It has been down for hours at a time, and the forecast
    /// must not wait on it.
    private static let openDataDeadline: Double = 12

    private static let oldestForecast: TimeInterval = 36 * 3600

    private struct Forecast: Sendable {
        let daily: MunicipioForecast
        let hourly: MunicipioHourly?
        let uvMax: [String: Int]
        /// When AEMET produced the web file; nil for an OpenData fallback.
        let issued: Date?
    }

    /// The web files, falling back to OpenData for a key holder when AEMET's web side fails.
    private static func forecast(for ine: String, web: AEMETWebClient,
                                 openData: AEMETClient?) async throws -> Forecast {
        async let hourlyLeg = try? await web.municipioHoraria(ine)
        do {
            let daily = try await web.municipioDiaria(ine)
            // A file nobody has rewritten for this long means AEMET's pipeline has stopped: not a forecast to trust.
            guard Date().timeIntervalSince(daily.elaborado) < oldestForecast else {
                throw AEMETWebClient.ClientError.decoding("forecast file is out of date")
            }
            var hourly = await hourlyLeg?.forecast
            if hourly == nil, let openData {
                hourly = try? await withDeadline(openDataDeadline) { try await openData.municipioHoraria(ine) }
            }
            return Forecast(daily: daily.forecast, hourly: hourly, uvMax: daily.uvMax, issued: daily.elaborado)
        } catch {
            // Offline, OpenData would fail the same way.
            guard let openData, (error as? URLError)?.code != .notConnectedToInternet else { throw error }
            let daily = try await withDeadline(openDataDeadline) { try await openData.municipioDiaria(ine) }
            let hourly = try? await withDeadline(openDataDeadline) { try await openData.municipioHoraria(ine) }
            return Forecast(daily: daily, hourly: hourly, uvMax: [:], issued: nil)
        }
    }

    /// Each place's forecast, a few places at a time, so one slow answer does not queue the others behind it.
    private static func forecasts(for locations: [Location], web: AEMETWebClient,
                                  openData: AEMETClient?) async -> [String: Result<Forecast, Error>] {
        await withTaskGroup(of: (String, Result<Forecast, Error>).self) { group in
            var waiting = locations.makeIterator()
            func addNext() {
                guard let location = waiting.next() else { return }
                group.addTask {
                    do { return (location.ine, .success(try await forecast(for: location.ine, web: web, openData: openData))) }
                    catch { return (location.ine, .failure(error)) }
                }
            }
            for _ in 0..<4 { addNext() }
            var results: [String: Result<Forecast, Error>] = [:]
            for await (ine, result) in group {
                results[ine] = result
                if !Task.isCancelled { addNext() }
            }
            return results
        }
    }

    private static func withDeadline<T: Sendable>(
        _ seconds: Double, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask(operation: operation)
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw CancellationError() }
            return first
        }
    }

    /// The avisos area to download for a place: its zone's, or the province's when the zone is unknown.
    private static func warningArea(for location: Location) -> String? {
        WarningZones.zones(forINE: location.ine).first.map { String($0.prefix(2)) }
            ?? AvisoArea.forProvincia(location.provinciaCode)
    }

    private static func day(_ date: Date, in timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func performRefresh(locations: [Location], force: Bool,
                                       onlyINE: String?, lean: Bool = false) async -> RefreshOutcome {
        // Drop cached snapshots for locations the user no longer tracks (and any long-stale leftover)
        // so the App Group cache stays bounded. Runs before the early-outs below so removed favourites
        // are cleaned up even when nothing needs fetching.
        SharedCache.prune(keepINEs: Set(locations.map(\.ine)))

        // A recent 429, rejected key or OpenData outage parks the keyed calls on passive refreshes (see
        // `SharedCache.refreshBackoffUntil`); a forced pull goes through, and a keyed success clears it. The
        // keyless forecast and warnings are never parked.
        var openData = makeClient()
        if !force, let until = SharedCache.refreshBackoffUntil, until > Date() {
            Self.log.log("OpenData skipped: parked by backoff until \(until.formatted(.iso8601), privacy: .public)")
            openData = nil
        }
        let client = openData
        let web = AEMETWebClient()
        var firstError: String?
        func note(_ error: Error) { if firstError == nil { firstError = message(for: error) } }

        // Locations that need fetching. A pull-to-refresh on one place (`onlyINE`) fetches just that
        // place — the whole favourites list is still pruned below, but their forecasts aren't refetched on
        // a manual swipe. Otherwise: everything on `force`, else those older than an hour or cached by a
        // build before the daily sky/wind fields existed (their days decode with sky == nil, which is why
        // every day rendered as a generic cloud until the next refresh).
        let stale: [Location]
        if let onlyINE, let one = locations.first(where: { $0.ine == onlyINE }) {
            stale = [one]
        } else {
            stale = force ? locations : locations.filter {
                isStale(SharedCache.snapshot(forINE: $0.ine))
            }
        }
        guard !stale.isEmpty else { return RefreshOutcome(events: [], didUpdate: false, errorMessage: nil) }
        // Bail before the network work if the trigger was already cancelled (app backgrounded, view gone).
        if Task.isCancelled { return .noop }

        // A station reports once per hour, and AEMET publishes it 20-40 min after the hour, so each place keeps
        // its last reading until the next one is due (that reading's time plus one hour plus a 30-minute
        // publish lag; see `observationDue`). A forced refresh always fetches. A skipped place reuses its last
        // good reading (carried forward in `WeatherSnapshot.make`) instead of blanking the observed card.
        // The national OpenData download below only runs when the website's station files fail.
        // Gate the keyed observation download on AEMET's own publish marker, not a fixed timer: a cheap keyless
        // RSS notifier (`observacionRssUpdated`) says when the dataset last refreshed, and the keyed call fires
        // only when that marker has advanced past the one stored from the last fetch. A forced or single-
        // location (`onlyINE`) pull always fetches and skips the RSS probe. When the RSS is unreachable, fall
        // back to the fint-based TTL so the cadence degrades, never breaks. Two distinct markers for two
        // distinct jobs: the RSS publish time drives fetch cadence (compared RSS-to-RSS), the freshest `fint`
        // drives the display gate and the TTL fallback — different clocks, never compared against each other.
        // Mirrors aura-android's `observationDueFromMarker` (unified-freshness spec).
        // Only a forced pull skips the RSS gate. A widget reload also scopes to one place (`onlyINE`) but
        // is a passive background pass: it must not download the national feed when nothing new is published.
        let alwaysFetch = force
        let now = Date()
        let areas = Set(stale.compactMap { warningArea(for: $0) })
        let primary = locations.first
        let bulletinComunidad: Comunidad? = primary.flatMap { p in
            stale.contains(where: { $0.ine == p.ine }) ? p.comunidad : nil
        }

        // These four legs share no data with each other, so they run concurrently instead of one after
        // another. A widget-triggered refresh (`refreshIfStale`) runs inside the extension's tight
        // execution window, and AEMET's two-call envelope+datos model means most of these are two HTTP
        // round trips apiece — run sequentially, a handful of them is enough to risk the extension being
        // killed mid-fetch before it ever reaches `WidgetCenter`, which just strands the cache at whatever
        // it last had. Each leg reports its own error via a tuple rather than the shared `note` closure,
        // which isn't safe to call concurrently from multiple child tasks; they're folded into `firstError`
        // below in the same priority order this function always used.
        async let observationsLeg: ([String: StationObservation], [StationObservation], Error?) = {
            guard !lean else { return ([:], [], nil) }
            // Each place's own station from the website first. The national OpenData download is only for
            // when the website itself fails.
            let (byPlace, websiteFailed) = await Self.stationReadings(for: stale, web: web, now: now,
                                                                     force: force)
            guard websiteFailed, let client else { return (byPlace, [], nil) }
            let rssMarker: Date? = alwaysFetch ? nil
                : try? await withDeadline(openDataDeadline) { try await client.observacionRssUpdated() }
            guard observationDueFromMarker(storedPublished: SharedCache.lastObservationPublished,
                                           rssMarker: rssMarker,
                                           storedFint: SharedCache.lastObservationFint,
                                           now: now, force: alwaysFetch) else { return (byPlace, [], nil) }
            do {
                let observations = try await withDeadline(openDataDeadline) { try await client.observacionTodas() }
                // Persist both markers for the next cycle: the freshest fint (display gate + TTL fallback) and,
                // when we read one, the RSS publish time (fetch cadence). They are different clocks.
                if let newest = observations.compactMap({ $0.timestamp }).max() {
                    SharedCache.lastObservationFint = newest
                }
                if let rssMarker { SharedCache.lastObservationPublished = rssMarker }
                return (byPlace, observations, nil)
            } catch { return (byPlace, [], error) }
        }()

        // Air quality comes from MITECO's national ICA feed (not AEMET), also one download for every
        // location. It never throws — an empty result on a miteco outage just leaves the card hidden and
        // never blocks the AEMET refresh.
        async let airStationsLeg: [MitecoAirQuality.Station] = lean ? [] : MitecoAirQuality.stations()

        // Fetch each distinct avisos area at most once, then resolve per location by zone. An area whose fetch
        // fails is left out of the result (not set to `[]`), so its locations keep the aviso they already had
        // instead of flapping to "none" and re-notifying on the next good fetch.
        async let alertsLeg: ([String: [WeatherAlert]], Error?) = {
            var alertsByArea: [String: [WeatherAlert]] = [:]
            var firstAreaError: Error?
            await withTaskGroup(of: (String, Result<[WeatherAlert], Error>).self) { group in
                for area in areas {
                    group.addTask {
                        do { return (area, .success(try await web.avisos(area: area))) }
                        catch {
                            guard let client else { return (area, .failure(error)) }
                            do {
                                return (area, .success(try await withDeadline(openDataDeadline) {
                                    try await client.avisos(area: area)
                                }))
                            } catch { return (area, .failure(error)) }
                        }
                    }
                }
                for await (area, result) in group {
                    switch result {
                    case .success(let alerts): alertsByArea[area] = alerts
                    case .failure(let error): if firstAreaError == nil { firstAreaError = error }
                    }
                }
            }
            return (alertsByArea, firstAreaError)
        }()

        // The Watch shows the primary location, so fetch its community bulletin once and attach it
        // there (only that snapshot carries the narrative — it's what the Watch renders).
        async let bulletinLeg: (ForecastBulletin?, Error?) = {
            guard !lean, let comunidad = bulletinComunidad else { return (nil, nil) }
            do { return (try await web.comunidadBulletin(comunidad), nil) }
            catch {
                guard let client, (error as? URLError)?.code != .notConnectedToInternet else { return (nil, error) }
                do {
                    return (try await withDeadline(openDataDeadline) {
                        try await client.comunidadBulletin(comunidad)
                    }, nil)
                } catch { return (nil, error) }
            }
        }()

        let (stationByPlace, observations, obsError) = await observationsLeg
        let airStations = await airStationsLeg
        let (alertsByArea, alertsError) = await alertsLeg
        if let alertsError { note(alertsError) }
        let (primaryBulletin, bulletinError) = await bulletinLeg

        // The station feed and the bulletin are extras: their failure hides or keeps a card, and only a rejected
        // key is worth telling the user about.
        func park(after error: Error) {
            if Self.isAuthRejection(error) {
                firstError = message(for: error)
                SharedCache.parkForRejectedKey(until: Date().addingTimeInterval(Self.authBackoff))
                Self.log.error("Backoff set (auth rejected) for \(Int(Self.authBackoff), privacy: .public)s")
            } else if !SharedCache.keyRejected, Self.isOpenDataUnavailable(error) {
                SharedCache.refreshBackoffUntil = Date().addingTimeInterval(Self.rateLimitBackoff)
                Self.log.error("Backoff set (OpenData unavailable) for \(Int(Self.rateLimitBackoff), privacy: .public)s")
                // The phone and the Watch draw on one AEMET key, so one device's 429 parks the other too.
                #if canImport(WatchConnectivity)
                if case AEMETClient.ClientError.rateLimited = error { WatchSync.shared.shareBackoff() }
                #endif
            }
        }
        // Warnings and bulletin errors count here only when they came from the OpenData fallback.
        let keyedErrors = [obsError, bulletinError as? AEMETClient.ClientError,
                           alertsError as? AEMETClient.ClientError].compactMap { $0 }
        keyedErrors.forEach(park)
        if keyedErrors.isEmpty, !observations.isEmpty { SharedCache.refreshBackoffUntil = nil }

        let forecasts = await Self.forecasts(for: stale, web: web, openData: client)

        var events: [RefreshEvent] = []
        var didUpdate = false
        for location in stale {
            // Read the still-cached snapshot once: it seeds the observation carry-forward when this cycle
            // skipped the hourly fetch, and it's the "old" value a notification compares against.
            let previous = SharedCache.snapshot(forINE: location.ine)
            let forecast: Forecast
            switch forecasts[location.ine] {
            case .success(let fetched): forecast = fetched
            case nil: continue
            case .failure(let error):
                // A cancelled run keeps what it did fetch and reports nothing for the rest.
                if Task.isCancelled { continue }
                note(error)
                if client != nil { park(after: error) }
                continue
            }
            let own = previous.flatMap { now.timeIntervalSince($0.updated) < leanReuseWindow ? $0 : nil }
            let observed = stationByPlace[location.ine]
                ?? StationObservation.nearest(toLatitude: location.latitude,
                                              longitude: location.longitude,
                                              in: observations)
            // Air quality and hourly UV are also independent of each other and of the pair above, so they
            // run concurrently too. Air quality: pull each pollutant from the nearest station that measures
            // it (O₃ and SO₂ often aren't at the closest, urban-traffic station), then compose the índice
            // from the worst pollutant — MITECO's own method — using its running means. A handful of POSTs
            // to MITECO's backend (a separate host, outside the AEMET budget); on a miss, fall back to the
            // single nearest station's published índice so the card still stands. Hourly UV comes from CAMS
            // (via Open-Meteo) — the per-hour granularity AEMET doesn't publish; AEMET's daily max stays the
            // official headline. One call/location to a separate free host; never throws — an empty result
            // just hides the hourly curve. © CAMS / Copernicus + Open-Meteo (both credited).
            async let breakdownLeg = MitecoAirQuality.breakdown(toLatitude: location.latitude,
                                                                longitude: location.longitude, in: airStations)
            async let uvHourlyLeg = OpenMeteoUV.fetch(latitude: location.latitude,
                                                      longitude: location.longitude)
            let breakdown = await breakdownLeg
            // A lean pass fetched no air quality: keep the place's own recent copy (it is station-specific).
            let airQuality = lean ? own?.airQuality
                : (MitecoAirQuality.composite(from: breakdown)
                    ?? MitecoAirQuality.nearest(toLatitude: location.latitude,
                                                longitude: location.longitude, in: airStations))
            let uvIndex = forecast.uvMax[day(now, in: location.timeZone)].map { UVIndex(value: $0) } ?? own?.uvIndex
            let uvHourly = await uvHourlyLeg
            let zones = WarningZones.zones(forINE: location.ine)
            let area = warningArea(for: location)
            let alerts: [WeatherAlert]? = area.flatMap { alertsByArea[$0] }
                .map { zones.isEmpty ? $0.unexpired(forProvince: location.provinciaCode, at: now)
                                     : $0.unexpired(forZones: zones, at: now) }
                ?? (area != nil ? previous?.warnings : nil)   // area fetch failed: keep the last avisos
            let alert = alerts?.current(at: now)
            // An older forecast file than the one already shown is ignored, unless the warning changed.
            if let issued = forecast.issued, let cached = SharedCache.forecastIssued(forINE: location.ine),
               issued < cached, own?.hasCurrentHourData == true,
               (alerts ?? []) == (previous?.warnings ?? []) {
                continue
            }
            let bulletin = location.ine == primary?.ine ? primaryBulletin : nil
            let snapshot = WeatherSnapshot.make(location: location, daily: forecast.daily, hourly: forecast.hourly,
                                                observed: observed, previousObserved: previous,
                                                alert: alert, alerts: alerts, issued: forecast.issued,
                                                airQuality: airQuality, uvIndex: uvIndex,
                                                uvHourly: uvHourly,
                                                bulletin: bulletin,
                                                keepPreviousBulletin: location.ine == primary?.ine && (lean || bulletinError != nil),
                                                timeZone: location.timeZone)
            // Record the before/after so the caller can notify. Only the primary location's event carries
            // `isPrimary`; the app acts only on that one (see `NotificationManager.evaluatePrimary`).
            events.append(RefreshEvent(old: previous, new: snapshot, isPrimary: location.ine == primary?.ine))
            // Don't let a thin snapshot overwrite a good one already cached for this location. The hourly
            // carry-forward in `make` already covers a wholly-absent feed (`hourly` nil); this catches the
            // other thin path — a fetch that *succeeded* but returned an empty/degenerate feed with no
            // resolvable current hour, which carry-forward (gated on `hourly` nil) skips. Matches the guard
            // on the Watch push (`WatchSync.upsertGuarded`); a real location switch or first-ever fetch,
            // where the existing cache is nil or itself thin, still writes.
            if snapshot.hasCurrentHourData || !(previous?.hasCurrentHourData ?? false) {
                SharedCache.upsert(snapshot)
                if let issued = forecast.issued { SharedCache.setForecastIssued(issued, forINE: location.ine) }
            }
            didUpdate = true
        }

        return RefreshOutcome(events: events, didUpdate: didUpdate, errorMessage: firstError)
    }

    /// The website's station reading for each place whose next one is due (every time when forced). A place
    /// left out keeps the reading it already had. `failed` says the website did not answer for some place;
    /// being offline does not count, since OpenData would not answer either.
    private static func stationReadings(for locations: [Location], web: AEMETWebClient, now: Date,
                                        force: Bool) async -> (readings: [String: StationObservation], failed: Bool) {
        let due = locations.filter {
            observationDue(anchor: SharedCache.snapshot(forINE: $0.ine)?.observedAt, now: now, force: force)
        }
        return await withTaskGroup(of: (String, StationObservation?, Bool).self) { group in
            for location in due {
                group.addTask {
                    do {
                        let reading = try await web.nearestReading(latitude: location.latitude,
                                                                   longitude: location.longitude, now: now)
                        return (location.ine, reading, false)
                    } catch {
                        return (location.ine, nil, (error as? URLError)?.code != .notConnectedToInternet)
                    }
                }
            }
            var readings: [String: StationObservation] = [:]
            var failed = false
            for await (ine, reading, error) in group {
                readings[ine] = reading
                failed = failed || error
            }
            return (readings, failed)
        }
    }

    private static let log = Logger(subsystem: "com.mab.Aura", category: "refresh")
    private static let authBackoff: TimeInterval = 60 * 60
    private static let rateLimitBackoff: TimeInterval = 10 * 60

    /// OpenData itself is not answering (or is throttling), so asking again soon would only cost time.
    private static func isOpenDataUnavailable(_ error: Error) -> Bool {
        switch error {
        case AEMETClient.ClientError.rateLimited: return true
        case AEMETClient.ClientError.http(let code): return code >= 500
        case let urlError as URLError: return urlError.code == .timedOut
        default: return false
        }
    }

    /// AEMET answers 401/403 when it rejects the api_key.
    private static func isAuthRejection(_ error: Error) -> Bool {
        switch error {
        case AEMETClient.ClientError.http(401), AEMETClient.ClientError.http(403): return true
        default: return false
        }
    }

    /// Localized message for any error surfaced while talking to AEMET (the AEMET status `desc` is
    /// server-returned data and is interpolated as-is).
    public static func message(for error: Error) -> String {
        switch error {
        case AEMETClient.ClientError.missingAPIKey:
            return auraString("error.missingKey")
        case AEMETClient.ClientError.rateLimited:
            return auraString("error.rateLimited")
        case AEMETClient.ClientError.http(401), AEMETClient.ClientError.http(403):
            // AEMET returns 401/403 when it rejects the api_key; that is an auth failure, not a
            // network fault, so point the user at their key rather than the generic network message.
            return auraString("error.invalidKey")
        case AEMETClient.ClientError.http(let code):
            return auraString("error.network", code)
        case AEMETClient.ClientError.aemetStatus(let code, let desc):
            return auraString("error.aemetStatus", code, desc)
        case AEMETClient.ClientError.decoding, AEMETWebClient.ClientError.decoding:
            return auraString("error.decoding")
        case AEMETWebClient.ClientError.http(let code):
            return auraString("error.network", code)
        case let urlError as URLError where urlError.code == .notConnectedToInternet:
            return auraString("error.offline")
        default:
            return auraString("error.generic")
        }
    }
}
