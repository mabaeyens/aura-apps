import AuraKit
import Combine
import Foundation

/// What the map viewer shows and plays. It opens on one picture; the rest of the series is downloaded only
/// when play is tapped, all of it before anything moves.
final class MapViewerModel: ObservableObject {
    enum State { case opening, ready, failed }
    struct Progress: Equatable { var done: Int; let total: Int }

    let kind: AuraMapKind

    @Published private(set) var radar: WebRadar
    @Published private(set) var channel: SatelliteChannel
    /// The area the radar picture covers.
    @Published private(set) var bounds: RadarBounds?
    @Published private(set) var frames: [MapFrame] = []
    @Published private(set) var index = 0
    @Published private(set) var state = State.opening
    @Published private(set) var progress: Progress?
    @Published private(set) var isPlaying = false
    /// Fewer than two pictures could be had, so there is nothing to animate.
    @Published private(set) var isTooShort = false

    private var sources: [FrameSource] = []
    private var isComplete = false
    private var work: Task<Void, Never>?
    private var playback: Task<Void, Never>?

    init(kind: AuraMapKind, radar: WebRadar) {
        self.kind = kind
        self.radar = radar
        let stored = UserDefaults.standard.string(forKey: SatelliteChannel.storageKey)
        channel = stored.flatMap(SatelliteChannel.init) ?? .infrared
    }

    var frame: MapFrame? { frames.indices.contains(index) ? frames[index] : nil }

    private var maxPixels: Int {
        switch kind {
        case .radar: return 1200
        case .satellite: return 800
        case .surface: return 2200
        }
    }

    func select(radar newRadar: WebRadar) {
        guard newRadar != radar else { return }
        radar = newRadar
        open()
    }

    func select(channel newChannel: SatelliteChannel) {
        guard newChannel != channel else { return }
        channel = newChannel
        UserDefaults.standard.set(newChannel.rawValue, forKey: SatelliteChannel.storageKey)
        open()
    }

    func open() {
        close()
        state = .opening
        bounds = nil
        work = Task {
            let found = await makeSources()
            guard !Task.isCancelled else { return }
            sources = found
            // Observations open on the newest picture there is; the charts open on the analysis.
            let order = kind == .surface ? found : found.reversed()
            var online = true
            for source in order {
                var first = await FrameLoader.cached(source, maxPixels: maxPixels)
                if first == nil, online {
                    do {
                        first = try await FrameLoader.fetch(source, maxPixels: maxPixels)
                    } catch AEMETWebClient.ClientError.http(404) {
                        // Not published: try the one before.
                    } catch {
                        // The site is not answering, so the other frames would only make the reader wait too.
                        online = false
                    }
                }
                guard !Task.isCancelled else { return }
                if let first {
                    frames = [first]
                    state = .ready
                    return
                }
            }
            state = .failed
        }
    }

    /// Stop everything and let go of the pictures.
    func close() {
        work?.cancel()
        pause()
        progress = nil
        isComplete = false
        isTooShort = false
        frames = []
        sources = []
        index = 0
    }

    func togglePlay() {
        if isPlaying { pause() } else if isComplete { play() } else { downloadThenPlay() }
    }

    func pause() {
        playback?.cancel()
        isPlaying = false
    }

    func seek(to newIndex: Int) {
        pause()
        if frames.indices.contains(newIndex) { index = newIndex }
    }

    private func downloadThenPlay() {
        guard progress == nil, state == .ready else { return }
        progress = Progress(done: 0, total: sources.count)
        isTooShort = false
        work = Task {
            let loaded = await FrameLoader.loadAll(sources, maxPixels: maxPixels) { [weak self] done in
                self?.progress?.done = done
            }
            guard !Task.isCancelled else { return }
            progress = nil
            guard loaded.count > 1 else { isTooShort = true; return }
            frames = loaded
            index = 0
            isComplete = true
            play()
        }
    }

    private func play() {
        isPlaying = true
        if index == frames.count - 1 { index = 0 }
        let step: Duration = kind == .surface ? .seconds(1) : kind == .radar ? .milliseconds(400) : .milliseconds(300)
        playback = Task {
            while !Task.isCancelled {
                let isLast = index == frames.count - 1
                // The newest picture is held for a moment before starting over.
                try? await Task.sleep(for: isLast ? step + .milliseconds(1200) : step)
                guard !Task.isCancelled, !frames.isEmpty else { return }
                index = isLast ? 0 : index + 1
            }
        }
    }

    // MARK: - Timelines

    private func makeSources() async -> [FrameSource] {
        switch kind {
        case .radar: return await radarSources()
        case .satellite: return satelliteSources()
        case .surface: return await surfaceSources()
        }
    }

    private func radarSources() async -> [FrameSource] {
        let web = AEMETWebClient()
        let code = radar.code
        let prefix = "\(FrameLoader.prefix)radar-\(code)-"
        let boundsKey = "viewer.bounds.\(code)"
        func source(_ time: Date, download: @escaping @Sendable () async throws -> Data) -> FrameSource {
            FrameSource(time: time, cacheName: "\(prefix)\(Int(time.timeIntervalSince1970)).img",
                        isRadarLayer: true, download: download)
        }

        if let series = try? await web.radarTimeline()[code], let oldest = series.first, let newest = series.last,
           let box = try? await web.radarBounds(newest) {
            // Frames older than the site still serves are of no further use.
            for (time, name) in Self.cachedRadarFrames(prefix: prefix) where time < oldest.time.timeIntervalSince1970 {
                try? FileManager.default.removeItem(at: FrameLoader.directory.appendingPathComponent(name))
            }
            bounds = box
            UserDefaults.standard.set([box.west, box.south, box.east, box.north], forKey: boundsKey)
            return series.map { ref in source(ref.time) { try await web.radarImage(ref) } }
        }

        // No connection: what is left on disk from an earlier look.
        guard let box = UserDefaults.standard.array(forKey: boundsKey) as? [Double], box.count == 4 else { return [] }
        bounds = RadarBounds(west: box[0], south: box[1], east: box[2], north: box[3])
        // At most what the site itself keeps, four hours: decoding everything a day left behind runs out of memory.
        let cached = Self.cachedRadarFrames(prefix: prefix).map(\.time)
        guard let last = cached.last else { return [] }
        return cached.filter { last - $0 <= 4 * 3600 }.suffix(24)
            .map { seconds in source(Date(timeIntervalSince1970: seconds)) { throw URLError(.notConnectedToInternet) } }
    }

    private static func cachedRadarFrames(prefix: String) -> [(time: TimeInterval, name: String)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: FrameLoader.directory,
                                                                  includingPropertiesForKeys: nil)) ?? []
        return files.map(\.lastPathComponent)
            .filter { $0.hasPrefix(prefix) }
            .compactMap { name in TimeInterval(name.dropFirst(prefix.count).dropLast(4)).map { ($0, name) } }
            .sorted { $0.0 < $1.0 }
    }

    private func satelliteSources() -> [FrameSource] {
        let web = AEMETWebClient()
        return SatelliteSlot.history(channel: channel).map { slot in
            FrameSource(time: slot.time, cacheName: "\(FrameLoader.prefix)sat-\(slot.file)") {
                try await web.satelliteImage(slot)
            }
        }
    }

    /// The charts of the newest run that has been published.
    private func surfaceSources() async -> [FrameSource] {
        let web = AEMETWebClient()
        var latest: [FrameSource] = []
        for run in SurfaceChart.runs() {
            latest = SurfaceChart.sequence(run: run).map { chart in
                FrameSource(time: chart.validTime, cacheName: "\(FrameLoader.prefix)surface-\(chart.file)",
                            isForecast: chart.isForecast) { try await web.surfaceChart(chart) }
            }
            if let analysis = latest.first, await FrameLoader.load(analysis, maxPixels: maxPixels) != nil { break }
        }
        return latest
    }
}
