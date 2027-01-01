import AuraKit
import os
import SwiftUI

@main
struct AuraApp: App {
    @StateObject private var store = LocationStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Open the WatchConnectivity session so we can push snapshots to the paired Watch.
        WatchSync.shared.activate()
        // Wire the notification delegate and re-request authorization for a returning opted-in user.
        NotificationManager.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                // Widget deep link: a per-location Lock Screen or Home widget carries `aura://location/<ine>`,
                // so a tap opens the app to the place that widget shows instead of the app's own active one.
                .onOpenURL { url in
                    if let link = AuraDeepLink.parse(url) {
                        store.open(ine: link.ine, showingWarning: link.showsWarning)
                    }
                }
                // Cache every saved location at launch so widgets have data whichever one is picked,
                // and sweep any stale radar frames and surface maps left in the Caches directory.
                .task {
                    RadarService.pruneCache()
                    SurfaceAnalysisService.pruneCache()
                    SatelliteService.pruneCache()
                    FrameLoader.pruneCache()
                    CoastService.pruneCache()
                    DiskCache.prune(prefix: "mountain-", olderThan: 7 * 24 * 60 * 60)
                    // Longer, so there is something to show offline.
                    DiskCache.prune(prefix: "sinobas-", olderThan: 30 * 24 * 60 * 60)
                    await AEMETService.refreshAllForWidgets(store.favorites)
                    // Also re-arm here, not just on `.background`: iOS cancels any pending BGTaskScheduler
                    // request outright when the user swipes the app away from the switcher, and that
                    // cancellation otherwise stands until the app happens to background again. Arming on
                    // launch closes that gap the moment the app is reopened.
                    AEMETService.scheduleBackgroundRefresh()
                }
                .onChange(of: scenePhase) { _, phase in
                    Logger(subsystem: "com.mab.Aura", category: "lock").log("Scene phase \(String(describing: phase), privacy: .public)")
                    switch phase {
                    case .active:
                        // Refresh widget data whenever the app comes to the foreground.
                        Task { await AEMETService.refreshAllForWidgets(store.favorites) }
                    case .background:
                        // Arm the next background top-up whenever we leave the foreground.
                        AEMETService.scheduleBackgroundRefresh()
                    default:
                        break
                    }
                }
        }
        // Opt-in background top-up (~30 min, subject to the system Background App Refresh setting). It
        // reschedules itself, refreshes the App Group cache (which reloads widgets and evaluates
        // notifications), and shows new data only when there is any.
        .backgroundTask(.appRefresh(AEMETService.backgroundRefreshIdentifier)) {
            AEMETService.scheduleBackgroundRefresh()
            _ = await AEMETService.refreshFromSharedLocations()
        }
    }
}
