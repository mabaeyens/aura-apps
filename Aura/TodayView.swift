import AuraKit
import SwiftUI
import UIKit
import WidgetKit

/// Reports whether the attached scroll view sits at its very top, driving the "MÁS" hint's fade. Uses
/// `onScrollGeometryChange` (iOS 18+, which the target devices run); on older systems it's a no-op and the
/// hint simply stays put — an acceptable fallback since the reliable scroll-offset API isn't there.
private struct FadeHintAtTop: ViewModifier {
    @Binding var atTop: Bool
    /// The one place the app animates. Honour Reduce Motion: when it's on, toggle the hint instantly
    /// instead of cross-fading, so the app carries no motion the setting doesn't already suppress.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y <= 2
            } action: { _, isTop in
                if reduceMotion { atTop = isTop }
                else { withAnimation(.easeOut(duration: 0.25)) { atTop = isTop } }
            }
        } else {
            content
        }
    }
}

/// "Hoy" — the forecast for the selected location, rendered as Aura's signature screen: the shared
/// `AuraForecastStack` (hero, hours, days, sun·wind, aviso, predicción) floating as frosted cards over
/// a full-bleed `AuraSky` whose light sits where the sun actually is for the hour. The same cards the
/// Apple Watch shows, resized.
///
/// It renders straight from the shared App Group cache: it asks the one coalesced
/// `AEMETService.refreshAllForWidgets` to fill the cache, then reads the snapshot — it never calls
/// AEMET directly, so it can't duplicate the launch refresh's requests.
struct TodayView: View {
    @EnvironmentObject private var store: LocationStore
    /// Compact on iPhone; regular on iPad and Mac (Designed for iPad). The sky stays full-bleed either
    /// way — only the card column is inset on the wider canvas so the cards don't stretch edge to edge.
    @Environment(\.horizontalSizeClass) private var hSizeClass
    /// Drives an on-screen refresh when the app returns from the background. `.task(id:)` fires only on
    /// appear and when the location changes — not on foreground — so an overnight-suspended app would keep
    /// showing last night's snapshot (and its stale sky) even as the widgets updated. Reloading here
    /// re-reads the cache and advances `loadedAt`, so the sky and every time-derived label catch up.
    @Environment(\.scenePhase) private var scenePhase

    /// The persisted hero-art family (landscape / cityscape). Drives which 48-asset grid the sky probes;
    /// changing it in Settings re-resolves the background on the next render.
    @AppStorage("heroFamily") private var heroFamily = HeroBackground.Family.landscape.rawValue

    @State private var snapshot: WeatherSnapshot?
    @State private var radar: AuraRadarInfo?
    @State private var surface: AuraSurfaceInfo?
    @State private var satellite: AuraSatelliteInfo?
    /// Chosen on the card or in the viewer.
    @AppStorage(SatelliteChannel.storageKey) private var satelliteChannel = SatelliteChannel.infrared
    /// The map open full screen.
    @State private var openedMap: AuraMapKind?
    @State private var national: AuraNationalInfo?
    @State private var beach: AuraBeachInfo?
    @State private var coastBulletin: CoastalBulletin?
    @State private var news: [NewsItem] = []
    @AppStorage(NewsService.enabledKey) private var showNews = true
    @State private var isLoading = false
    @State private var errorMessage: String?
    /// The last refresh failed while an older snapshot is still on screen: say so instead of leaving only the stamp.
    @State private var refreshFailedWithCache = false
    /// The last refresh failed because AEMET rejected the key (shown instead of the generic failure notice).
    @State private var refreshKeyRejected = false
    /// Which location `snapshot` belongs to, and when it was read — so a tab re-appearance or app
    /// foreground doesn't trigger a refresh when the on-screen data is already recent.
    @State private var loadedINE: String?
    @State private var loadedAt: Date?
    /// When the last manual pull-to-refresh actually hit AEMET — drives the pull-to-refresh cooldown so a
    /// burst of swipes within a minute can't hammer the API.
    @State private var lastForcedAt: Date?
    /// True while the Hoy scroll sits at the very top; drives the "MÁS" hint (shown only at the top,
    /// faded out the moment the user scrolls). Updated via `onScrollGeometryChange` on iOS 18+.
    @State private var atTop = true

    /// The card column's max width on iPad/Mac (regular width). The cards are capped to this and centred
    /// so they don't stretch across a wide window; the sky behind them is the full-bleed procedural
    /// `AuraSky` (see `skyBackground`).
    private static let columnMaxWidth: CGFloat = 620

    /// AEMET updates municipal forecasts only a few times a day; don't refresh the same location
    /// more often than this except on an explicit pull-to-refresh.
    private static let minInterval: TimeInterval = 15 * 60

    /// Pull-to-refresh cooldown: once a manual refresh fires, ignore further pulls within this window so a
    /// burst of swipes can't hammer AEMET. Matches aura-android's one-minute pull-to-refresh gate.
    private static let forceInterval: TimeInterval = 60

    /// The sunless hero art for the current sky+time, or `nil` to fall back to the procedural `AuraSky`.
    /// Probes only the shipped assets in the app bundle; `AuraSky` still draws the live sun/moon on top.
    /// Uses `displayNow`/`displaySnapshot` so a DEBUG screenshot run's fake time and sky pick the matching
    /// art, not the wall-clock's.
    private var heroImage: Image? {
        HeroBackground.heroImage(for: resolvedDisplaySnapshot, now: displayNow,
                                 family: HeroBackground.Family(storage: heroFamily),
                                 exists: { UIImage(named: $0) != nil })
    }

    /// Whether any `city_*` art is actually in the bundle. Until it is, there's nothing to switch to, so
    /// the family selector stays hidden (same gate as Settings).
    private var hasCityscapeArt: Bool {
        HeroBackground.assetNames(for: .cityscape).contains { UIImage(named: $0) != nil }
    }

    /// The wide per-condition hero for the current family, used on the regular-width (iPad / Mac) canvas
    /// where the portrait phone rasters can't reflow. It's the 4:3 twin of the portrait 8×6 grid, so the
    /// condition and time of day are baked into the art and `AuraSky` draws only the live sun/moon on top.
    /// Nil for an unknown sky (or before the art ships) → the procedural sky fills in.
    private var wideHeroImage: Image? {
        HeroBackground.wideImage(for: resolvedDisplaySnapshot, now: displayNow,
                                 family: HeroBackground.Family(storage: heroFamily),
                                 exists: { UIImage(named: $0) != nil })
    }

    /// The instant Aura renders "now" from. Normally the load time, so the sky and every time-derived
    /// label match the data on screen. In DEBUG a screenshot run can pin it to any moment via
    /// `AURA_FAKE_DATE`, so the sun/moon position renders exactly as it would on-device at that instant.
    private var displayNow: Date {
        #if DEBUG
        if let overridden = ScreenshotOverride.now { return overridden }
        #endif
        return loadedAt ?? Date()
    }

    /// The snapshot to render. In DEBUG a screenshot run can swap the current sky condition via
    /// `AURA_FAKE_SKY` (an AEMET code), rename the displayed city via `AURA_FAKE_CITY`, and inject a
    /// synthetic aviso card via `AURA_FAKE_ALERT` — so a single clear day can produce every veil, city and
    /// warning for the store shots. Overrides compose; any subset can be set.
    private var displaySnapshot: WeatherSnapshot? {
        #if DEBUG
        if var base = snapshot {
            if let sky = ScreenshotOverride.skyCode { base = base.overridingSky(sky) }
            if let city = ScreenshotOverride.city { base = base.overridingCity(city.name, provincia: city.provincia) }
            if let alert = ScreenshotOverride.alert { base = base.overridingAlert(level: alert.level, phenomenon: alert.phenomenon) }
            return base
        }
        #endif
        return snapshot
    }

    /// `displaySnapshot` re-anchored to `displayNow`, so the full-bleed sky backdrop and the per-condition
    /// hero art it picks track the *displayed* hour's sky — the same transform `AuraForecastStack` applies
    /// before drawing the hero card. Without it the backdrop stayed on the frozen fetch-hour sky and could
    /// depict a different condition than the hero icon sitting on top after a day change. See
    /// `WeatherSnapshot.resolved(at:)`.
    private var resolvedDisplaySnapshot: WeatherSnapshot? {
        displaySnapshot?.resolved(at: displayNow)
    }

    /// The active aviso to surface at the top of the screen, if any. Reads from `displaySnapshot` so a
    /// DEBUG screenshot run's overridden snapshot is honoured. When non-nil it lights the hero aviso badge
    /// and tints the "MÁS" scroll hint, so an active warning is visible before the user reaches its card.
    private var activeAlert: WeatherAlert? { displaySnapshot?.activeAlert(at: Date()) }

    /// The asked-for warning's place, once its warning card is on screen.
    private var warningTarget: String? {
        guard let ine = store.pendingWarningINE, ine == displaySnapshot?.ine, activeAlert != nil else { return nil }
        return ine
    }

    var body: some View {
        NavigationStack {
            ZStack {
                skyBackground
                Group {
                    if let location = store.selected {
                        content(for: location)
                    } else {
                        ContentUnavailableView(
                            auraString("today.empty.title"),
                            systemImage: "mappin.slash",
                            description: Text(auraString("today.empty.body"))
                        )
                    }
                }
                .environment(\.colorScheme, .dark)   // light text + dark frosted cards over the sky
            }
            // No bottom tab bar (it chromed the sky): the other sections open from a discreet frosted
            // menu on the hero, so the clean sky, landscape and editorial text own the screen.
            .overlay(alignment: .topTrailing) { heroMenu }
            // The "MÁS" hint is a fixed overlay pinned to the bottom of the screen (not part of the scroll
            // content): it shows only while the scroll sits at the very top and fades fully the instant the
            // user scrolls (see `atTop` / `FadeHintAtTop`), so it never drifts up with the cards.
            .overlay(alignment: .bottom) { scrollHint }
            .toolbar(.hidden, for: .navigationBar)    // immersive: the hero card carries the location name
        }
        .sheet(item: $route) { route in
            switch route {
            case .forecast:  ForecastTextView()
            case .mountain:  MountainView()
            case .sinobas:   SinobasView()
            case .locations: LocationsView()
            case .settings:  SettingsView()
            case .help:      HelpView()
            case .tip:       TipJarView()
            }
        }
        .task(id: store.selectedINE) { await load(force: false) }
        .onChange(of: satelliteChannel) {
            Task { await loadSatellite(force: false) }
        }
        // Switched off in Settings: drop the headlines and their cache. Back on: fetch them.
        .onChange(of: showNews) {
            Task { news = await NewsService.latest() }
        }
        // A warning asked for from a widget must not open behind a sheet.
        .onChange(of: store.pendingWarningINE) { _, ine in
            if ine != nil { route = nil }
        }
        // Returning from the background re-reads the cache (the throttle in `load` still skips a fetch
        // when the on-screen data is recent), so the app catches up with the widgets instead of freezing
        // on the state it was suspended in.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load(force: false) } }
        }
    }

    /// The full-bleed sky behind everything.
    /// - iPhone (compact): the sunless 8×6 hero art (condition-baked) bleeds edge to edge behind the sun.
    /// - iPad / Mac (regular): the portrait phone rasters can't reflow to a wide/landscape canvas without
    ///   being cropped to ribbons, so use the wide per-condition hero (the 4:3 twin of the 8×6 grid) with
    ///   the condition and time baked in and only the live sun/moon drawn on top. For an unknown sky (or
    ///   before the art ships) `wideHeroImage` is nil and the fully procedural `AuraSky` fills the canvas.
    @ViewBuilder private var skyBackground: some View {
        if hSizeClass == .regular {
            AuraSky(snapshot: resolvedDisplaySnapshot, now: displayNow,
                    heroImage: wideHeroImage, heroCarriesCondition: true,
                    heroHorizon: HeroBackground.wideBaseHorizon(HeroBackground.Family(storage: heroFamily)),
                    heroAspect: HeroBackground.wideBaseAspect)
                .ignoresSafeArea()
        } else {
            // `.bottom` anchor + `heroHorizon` pin a low dawn/dusk sun just above the portrait art's
            // skyline (mountain peak / tallest rooftop) so it sits in the calm sky, not on the scenery —
            // the same fix the Watch and the wide iPad canvas already get.
            AuraSky(snapshot: resolvedDisplaySnapshot, now: displayNow, heroImage: heroImage,
                    heroAnchor: .bottom,
                    heroHorizon: HeroBackground.heroHorizon(HeroBackground.Family(storage: heroFamily)),
                    heroAspect: HeroBackground.heroAspect)
                .ignoresSafeArea()
        }
    }

    /// The sections that used to be tabs, now reachable from the hero menu. Presented as sheets (each
    /// brings its own navigation and title; swipe down to dismiss).
    private enum MenuRoute: Int, Identifiable { case forecast, mountain, sinobas, locations, settings, help, tip; var id: Int { rawValue } }
    @State private var route: MenuRoute?

    /// A discreet frosted control in the hero's top-trailing corner — opposite the editorial text — that
    /// opens Predicción, Ubicaciones and Ajustes without a persistent bottom bar.
    private var heroMenu: some View {
        Menu {
            // Switch the hero-art family right from the menu (mirrors the Settings control), so the theme is
            // one tap from the hero itself. Only offered once cityscape art ships (`hasCityscapeArt`).
            if hasCityscapeArt {
                Picker(auraString("settings.background.section"), selection: $heroFamily) {
                    ForEach(HeroBackground.Family.allCases, id: \.rawValue) { family in
                        Text(family.displayName).tag(family.rawValue)
                    }
                }
                Divider()
            }
            Button { route = .forecast }  label: { Label(auraString("card.forecast.title"), systemImage: "text.alignleft") }
            Button { route = .mountain }  label: { Label(auraString("mountain.title"), systemImage: "mountain.2") }
            Button { route = .sinobas }   label: { Label(auraString("sinobas.title"), systemImage: "tornado") }
            Button { route = .locations } label: { Label(auraString("locations.title"), systemImage: "mappin.and.ellipse") }
            Button { route = .settings }  label: { Label(auraString("settings.title"), systemImage: "gearshape") }
            Button { route = .help }      label: { Label(auraString("help.title"), systemImage: "questionmark.circle") }
            Divider()
            Button { route = .tip }       label: { Label(auraString("tip.title"), systemImage: "waterbottle") }
        } label: {
            Image(systemName: "line.3.horizontal")
                .auraFont(17, relativeTo: .body, weight: .semibold)
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.28), radius: 6, y: 1)
                // The visible frosted circle stays 38, but the tappable area is padded out to the
                // 44pt HIG minimum — this is the only navigation control on the screen.
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .accessibilityLabel(auraString("today.menu.a11y"))
        .padding(.trailing, 16)
        .padding(.top, 4)
        .environment(\.colorScheme, .dark)
    }

    /// A gentle "MÁS ⌄" affordance pinned to the bottom of the screen, inviting a scroll to the cards.
    /// Shown only while the scroll is at the very top (`atTop`) and faded fully once the user scrolls, so
    /// it never rides up with the content. Only present when there's a forecast to reveal. When the
    /// location has an active aviso, a level-tinted warning triangle sits beside the hint (not above the
    /// summary), so the same glance that says "scroll for more" also says "there's a warning down here".
    @ViewBuilder private var scrollHint: some View {
        if snapshot != nil {
            VStack(spacing: 2) {
                // The aviso sign sits to the left of "MÁS" on the same line (icon only here; the word is
                // up in the hero). The chevron is centred under both. No aviso: just "MÁS" and the chevron.
                HStack(spacing: 8) {
                    if let alert = activeAlert {
                        Image(systemName: alert.symbol(at: Date()))
                            .auraFont(12, relativeTo: .caption, weight: .bold)
                            .foregroundStyle(Palette.alert(alert.level))
                    }
                    Text(auraString("today.more"))
                        .auraFont(11, relativeTo: .caption, weight: .bold).tracking(2)
                        .foregroundStyle(.white.opacity(0.85))
                }
                Image(systemName: "chevron.down")
                    .auraFont(12, relativeTo: .caption, weight: .semibold)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .shadow(color: .black.opacity(0.35), radius: 5, y: 1)
            .padding(.bottom, 8)
            .opacity(atTop ? 1 : 0)
            // With a warning, the hint is also a button that goes to it.
            .contentShape(Rectangle())
            .onTapGesture { store.pendingWarningINE = displaySnapshot?.ine }
            .allowsHitTesting(atTop && activeAlert != nil)
            .accessibilityAddTraits(activeAlert != nil ? .isButton : [])
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(activeAlert.map { alert in
                auraString("today.scroll.a11yWithAlert", [alert.phenomenon ?? alert.event,
                                                          alert.startMoment().map { auraString("aviso.starts", $0) }]
                    .compactMap { $0 }.joined(separator: ", "))
            } ?? auraString("today.scroll.a11y"))
            .environment(\.colorScheme, .dark)
        }
    }

    @ViewBuilder
    private func content(for location: Location) -> some View {
        // The hero fills the first screen (see `heroFillHeight`), so `geo` gives it the scroll viewport
        // height and the cards start just below the fold — the clean sky + landscape read on their own.
        GeometryReader { geo in
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 14) {
                        if let snap = displaySnapshot {
                            if store.apiKeyPresent, refreshKeyRejected || SharedCache.keyRejected {
                                // AEMET said the key is expired or invalid: say that, not a generic "couldn't update".
                                notice {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Label(auraString("error.invalidKey"), systemImage: "key")
                                        Text(auraString("settings.key.requestSteps")).font(.footnote)
                                        Link(destination: AuraKeychain.requestURL) {
                                            Label(auraString("settings.key.request"), systemImage: "arrow.up.right.square")
                                        }
                                        KeyPasteButton { saved in
                                            if saved { refreshKeyRejected = false; Task { await load(force: true) } }
                                        }
                                    }
                                }
                            } else if refreshFailedWithCache, snap.freshness(at: displayNow) != .fresh {
                                notice { Label(auraString("today.refreshFailed", AuraTime.stamp(snap.updated, now: displayNow)),
                                               systemImage: "wifi.slash") }
                            } else if isLoading, snap.freshness(at: displayNow) != .fresh {
                                notice { HStack(spacing: 8) { ProgressView().tint(.white); Text(auraString("common.loading")) } }
                            }
                            AuraForecastStack(snapshot: snap, size: .phone, now: displayNow,
                                              radar: radar, surface: surface, satellite: satellite,
                                              national: national, news: showNews ? news : [],
                                              heroFillHeight: geo.size.height)
                                .coastal(beach: beach, coast: Coast.of(ine: snap.ine), bulletin: coastBulletin)
                        } else if isLoading {
                            notice { HStack(spacing: 8) { ProgressView().tint(.white); Text(auraString("common.loading")) } }
                        } else if let errorMessage {
                            notice {
                                VStack(alignment: .leading, spacing: 10) {
                                    // Offline with nothing saved: there is no "last data" to speak of.
                                    Label(errorMessage == auraString("error.offline")
                                          ? auraString("today.offlineNoData") : errorMessage,
                                          systemImage: "exclamationmark.triangle")
                                    Button(auraString("today.retry")) { Task { await load(force: true) } }
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    // On iPad and Mac the window is far wider than a phone; cap the card column to a comfortable
                    // reading width and centre it, so the cards sit inset over a full-bleed sky instead of
                    // stretching the full window width. iPhone (compact) keeps the full width.
                    .frame(maxWidth: hSizeClass == .regular ? Self.columnMaxWidth : .infinity)
                    .frame(maxWidth: .infinity)   // centre the capped column in the scroll view's full width
                    .padding(.top, 40)      // start the editorial text a touch lower, off the status bar
                    .padding(.bottom, 64)   // let the sky's horizon breathe below the last card
                }
                .scrollContentBackground(.hidden)
                .modifier(FadeHintAtTop(atTop: $atTop))   // fade the "MÁS" hint out the moment we leave the top
                .refreshable { await load(force: true) }
                .environment(\.auraShowWarning, AuraAction { _ in store.pendingWarningINE = displaySnapshot?.ine })
                .environment(\.auraOpenMap, AuraAction { openedMap = $0 })
                .fullScreenCover(item: $openedMap) { kind in
                    MapViewerView(kind: kind, radar: viewerRadar)
                }
                // A tapped warning sign, here or on a widget: go to the warning card once it is on screen.
                .task(id: warningTarget) {
                    guard warningTarget != nil else { return }
                    try? await Task.sleep(for: .milliseconds(250))   // let the stack lay out
                    guard !Task.isCancelled else { return }
                    withAnimation {
                        reader.scrollTo(AuraForecastStack.warningAnchor, anchor: UnitPoint(x: 0.5, y: 0.12))
                    }
                    store.pendingWarningINE = nil
                }
            }
        }
    }

    /// The radar the viewer opens on: the one on the card, or else the closest to the place.
    private var viewerRadar: WebRadar {
        WebRadar.all.first { $0.name == radar?.siteName }
            ?? store.selected.flatMap { WebRadar.covering(latitude: $0.latitude, longitude: $0.longitude).first }
            ?? WebRadar.all[0]
    }

    /// A translucent banner used for the API-key prompt, loading and error states, so they sit on the
    /// sky like the cards do.
    private func notice<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.9))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func load(force: Bool) async {
        guard let location = store.selected else { return }
        // Throttle: if we already show this location's data and it's recent, don't trigger a refresh
        // just because the view re-appeared. Pull-to-refresh (force) always refreshes.
        if !force, snapshot?.ine == location.ine, loadedINE == location.ine,
           let at = loadedAt, Date().timeIntervalSince(at) < Self.minInterval {
            return
        }
        // Pull-to-refresh cooldown: a manual refresh just hit AEMET, so treat further pulls within the next
        // minute as no-ops — the data already on screen stays put rather than firing another API round.
        if force, errorMessage == nil, let at = lastForcedAt, Date().timeIntervalSince(at) < Self.forceInterval {
            return
        }
        if force { lastForcedAt = Date() }
        isLoading = true
        errorMessage = nil
        refreshFailedWithCache = false
        refreshKeyRejected = false
        // Another town's radar, beach and sea must not stay on screen while this one loads.
        if loadedINE != location.ine { beach = nil; coastBulletin = nil; radar = nil }
        // What is already cached goes on screen at once; the refresh replaces it when it lands.
        if let cached = SharedCache.snapshot(forINE: location.ine) { snapshot = cached }
        // A manual pull-to-refresh (force) refreshes only the place on screen; a passive load (launch,
        // returning to foreground) fills every stale favourite. Either way the shared national feeds are
        // fetched once and the whole favourites list is pruned/watch-synced. Read this location's snapshot
        // back out of the cache afterwards.
        let onlyINE = force ? location.ine : nil
        var refreshError = await AEMETService.refreshAllForWidgets(store.favorites, force: force, onlyINE: onlyINE)
        // A location just added (or switched to) can miss an already-running refresh that was in flight
        // before it existed: the gate coalesces this call onto that run, which never fetched it. If its
        // snapshot still isn't cached, run one more pass now that the earlier run has finished and the
        // gate is clear, so it fetches the new location without waiting for a manual pull-to-refresh. A pass that
        // failed is not repeated: it would only keep the reader waiting for the same answer.
        if refreshError == nil, SharedCache.snapshot(forINE: location.ine) == nil {
            refreshError = await AEMETService.refreshAllForWidgets(store.favorites, force: force,
                                                                   onlyINE: location.ine)
        }
        // Another place was picked while this one was loading: its own load is running.
        guard store.selected?.ine == location.ine else { return }
        if let snap = SharedCache.snapshot(forINE: location.ine) {
            snapshot = snap
            loadedINE = location.ine
            loadedAt = Date()
            // Mirror the on-screen location to the paired Watch (as its active), plus the whole favourites
            // menu and their snapshots, so the Watch can switch to any saved place on its own.
            WatchSync.shared.send(active: snap, favorites: store.favorites)
            // Record the active location and nudge the widgets so an unpinned glance follows the app to
            // this place (even when its data was already cached and the refresh reported no change).
            SharedCache.activeINE = location.ine
            WidgetCenter.shared.reloadAllTimelines()
            errorMessage = nil
            refreshFailedWithCache = refreshError != nil
            refreshKeyRejected = refreshError == auraString("error.invalidKey")
            // Side by side, so one slow source does not hold up the cards behind it.
            async let radarCard: Void = loadRadar(for: location, force: force)
            async let satelliteCard: Void = loadSatellite(force: force)
            async let surfaceCard: Void = loadSurface()
            async let nationalCard: Void = loadNational(force: force)
            async let coastCard: Void = loadCoast(for: location, force: force)
            async let newsCard: Void = loadNews(force: force)
            _ = await (radarCard, satelliteCard, surfaceCard, nationalCard, coastCard, newsCard)
        } else {
            // Nothing cached yet and the refresh couldn't fill it — surface why, if we know.
            errorMessage = refreshError ?? (SharedCache.keyRejected ? auraString("error.invalidKey") : auraString("today.loadError"))
        }
        isLoading = false
        // Nothing to go to (the warning has since ended): drop the request, so it can't fire later.
        if activeAlert == nil { store.pendingWarningINE = nil }
    }

    /// Fetch (or reuse the ≤10-min cache of) the nearest regional radar frame and decode it for the
    /// card. A miss just leaves `radar` nil, so the card is dropped rather than showing an empty box.
    private func loadRadar(for location: Location, force: Bool) async {
        let frame = await RadarService.frame(for: location, force: force)
        guard store.selected?.ine == location.ine else { return }
        guard let frame, let image = UIImage(data: frame.data) else { radar = nil; return }
        radar = AuraRadarInfo(image: Image(uiImage: image), siteName: frame.siteName, time: frame.time,
                              websiteScale: frame.isWebsite)
    }

    private func loadNews(force: Bool) async {
        news = await NewsService.latest(force: force)
    }

    /// The latest satellite picture, one for the whole country. A miss on the first look leaves the card
    /// out; once it is there, or on another channel, it stays so the channel can be changed back.
    private func loadSatellite(force: Bool) async {
        let channel = satelliteChannel
        let frame = await SatelliteService.frame(channel, force: force)
        // Another channel was chosen while this one was loading.
        guard channel == satelliteChannel else { return }
        guard frame != nil || satellite != nil || channel != .infrared else { return }
        satellite = AuraSatelliteInfo(channel: channel, image: frame.map { Image(uiImage: $0.image) },
                                      time: frame?.time) { satelliteChannel = $0 }
    }

    /// The beach and sea cards of a coastal town. An inland one has neither, and nothing is asked for.
    private func loadCoast(for location: Location, force: Bool) async {
        await loadBeach(ine: location.ine, force: force)
        guard let coast = Coast.of(ine: location.ine) else { coastBulletin = nil; return }
        let bulletin = await CoastService.bulletin(coast, force: force)
        if store.selected?.ine == location.ine { coastBulletin = bulletin }
    }

    private func loadBeach(ine: String, force: Bool) async {
        let beaches = Beach.of(ine: ine)
        guard let chosen = CoastService.chosenBeach(among: beaches, ine: ine) else { beach = nil; return }
        let forecast = await CoastService.forecast(chosen, force: force)
        // The town, or the beach within it, changed while this was loading.
        guard store.selected?.ine == ine, chosen == CoastService.chosenBeach(among: beaches, ine: ine) else { return }
        // With one beach and nothing to show there is no card; with several, it stays so another can be tried.
        guard beaches.count > 1 || forecast?.upcoming().isEmpty == false else { beach = nil; return }
        beach = AuraBeachInfo(beaches: beaches, selected: chosen, forecast: forecast) { picked in
            CoastService.choose(picked)
            Task { await loadBeach(ine: ine, force: false) }
        }
    }

    /// Fetch (or reuse the cache of) AEMET's surface analysis map and hand it to the card already decoded
    /// and rotated upright. Location-independent (one national map) and deliberately not tied to pull-to-
    /// refresh: the chart is byte-identical within a 12 h slot, so the service re-fetches only when the slot
    /// turns over and otherwise serves disk, keeping the AEMET budget flat. A miss just leaves `surface` nil.
    private func loadSurface() async {
        guard let frame = await SurfaceAnalysisService.frame() else { surface = nil; return }
        surface = AuraSurfaceInfo(image: Image(uiImage: frame.image), issue: frame.issue,
                                  isForecast: frame.isForecast)
    }

    /// Fetch (or reuse the ≤6 h cache of) today's national forecast for the card, and hand the card the
    /// lazy loaders the sheet uses for the other horizons — so opening the app pulls at most `hoy` (gated),
    /// and the Mañana / Pasado / Medio-plazo products are fetched only if the sheet is opened. A miss leaves
    /// `national` nil, so the card is dropped rather than shown empty.
    private func loadNational(force: Bool) async {
        guard let today = await NationalTextService.today(force: force) else { national = nil; return }
        national = AuraNationalInfo(
            today: today,
            loadDay: { day in await NationalTextService.bulletin(day) },
            loadMedioplazo: { await NationalTextService.medioplazo() }
        )
    }
}
