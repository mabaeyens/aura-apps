import Foundation
import ImageIO
import UIKit

/// One slot of a map's timeline: when it is for, the file it is kept in and how to get it.
nonisolated struct FrameSource: Sendable {
    let time: Date
    let cacheName: String
    var isForecast = false
    /// A radar layer, whose out-of-reach mask is toned down.
    var isRadarLayer = false
    let download: @Sendable () async throws -> Data
}

/// A downloaded and decoded picture, ready to be shown without further work.
nonisolated struct MapFrame: Sendable {
    let time: Date
    let image: UIImage
    var isForecast = false
}

/// Downloads and decodes the pictures the map viewer animates, keeping the raw files in Caches so a second
/// look, or one without a connection, does not download them again.
nonisolated enum FrameLoader {
    static let prefix = "viewer-"
    private static let maxConcurrent = 3

    static var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    /// One frame, from disk or downloaded. Nil when it cannot be had.
    @concurrent
    static func load(_ source: FrameSource, maxPixels: Int) async -> MapFrame? {
        if let frame = await cached(source, maxPixels: maxPixels) { return frame }
        guard !Task.isCancelled else { return nil }
        return try? await fetch(source, maxPixels: maxPixels)
    }

    @concurrent
    static func cached(_ source: FrameSource, maxPixels: Int) async -> MapFrame? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(source.cacheName)),
              let image = decode(data, maxPixels: maxPixels, isRadarLayer: source.isRadarLayer) else { return nil }
        return MapFrame(time: source.time, image: image, isForecast: source.isForecast)
    }

    /// Downloads one frame and keeps it. Throws when the download fails, so a dead site can be told from a
    /// picture that was never published.
    @concurrent
    static func fetch(_ source: FrameSource, maxPixels: Int) async throws -> MapFrame? {
        let data = try await source.download()
        guard let image = decode(data, maxPixels: maxPixels, isRadarLayer: source.isRadarLayer) else { return nil }
        try? data.write(to: directory.appendingPathComponent(source.cacheName), options: .atomic)
        return MapFrame(time: source.time, image: image, isForecast: source.isForecast)
    }

    /// Every frame that can be had, in time order, a few at a time. `progress` counts the ones settled.
    static func loadAll(_ sources: [FrameSource], maxPixels: Int,
                        progress: @MainActor @Sendable (Int) -> Void) async -> [MapFrame] {
        await withTaskGroup(of: MapFrame?.self) { group in
            var waiting = sources.makeIterator()
            var frames: [MapFrame] = []
            var settled = 0
            for _ in 0..<maxConcurrent {
                if let next = waiting.next() { group.addTask { await load(next, maxPixels: maxPixels) } }
            }
            while let frame = await group.next() {
                if let frame { frames.append(frame) }
                settled += 1
                await progress(settled)
                if !Task.isCancelled, let next = waiting.next() {
                    group.addTask { await load(next, maxPixels: maxPixels) }
                }
            }
            return frames.sorted { $0.time < $1.time }
        }
    }

    /// Delete viewer pictures older than a day.
    static func pruneCache(olderThan maxAge: TimeInterval = 24 * 60 * 60) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let cutoff = Date().addingTimeInterval(-maxAge)
        for file in files where file.lastPathComponent.hasPrefix(prefix) {
            guard let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate, modified < cutoff else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Decode now, no bigger than `maxPixels` on the longer side: a full radar layer is about 46 MB decoded,
    /// too much to hold two dozen of.
    static func decode(_ data: Data, maxPixels: Int, isRadarLayer: Bool = false) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: isRadarLayer ? RadarMask.removed(from: image) : image)
    }
}
