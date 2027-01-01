import Foundation

/// Values fetched for a screen, kept as JSON files in Caches so they can be shown again without asking, and
/// without a connection.
enum DiskCache {
    static var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    /// Whatever copy is on disk, however old.
    static func stored<Value: Codable>(_ name: String) -> Value? {
        (try? Data(contentsOf: directory.appendingPathComponent(name)))
            .flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    /// The copy on disk while it is younger than `ttl`, else a new one, else whatever copy there is.
    static func value<Value: Codable & Sendable>(_ name: String, ttl: TimeInterval, force: Bool = false,
                                                 fetch: () async throws -> Value) async -> Value? {
        let url = directory.appendingPathComponent(name)
        let stored = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if !force, let stored, let modified, Date().timeIntervalSince(modified) < ttl { return stored }
        guard let fresh = try? await fetch() else { return stored }
        try? JSONEncoder().encode(fresh).write(to: url, options: .atomic)
        return fresh
    }

    /// Delete files starting with `prefix` that have not been written for `maxAge`.
    static func prune(prefix: String, olderThan maxAge: TimeInterval) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let cutoff = Date().addingTimeInterval(-maxAge)
        for file in files where file.lastPathComponent.hasPrefix(prefix) {
            guard let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate, modified < cutoff else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
}
