import Foundation

/// Bounded on-disk overflow buffer — mirrors the Android `Spill`. Anything we
/// can't send now (offline, waiting for Wi-Fi, crash tail) is written as a file
/// and replayed on the next drain. Total size is capped; oldest files are
/// evicted first so the SDK can never fill the device.
///
/// File name: `<kind>-<millis>-<rand>.json`, where kind is `e` (events) or
/// `m` (media/screen frames) so a drain can choose to hold media back on cellular.
final class Spill {
    private let dir: URL
    private let maxBytes: Int64
    private let fm = FileManager.default
    private let q = DispatchQueue(label: "co.il.doogree.hotmaps.spill")

    init(root: URL, maxBytes: Int64) {
        self.dir = root.appendingPathComponent("hotmaps-spill", isDirectory: true)
        self.maxBytes = maxBytes
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func write(kind: Character, body: String) {
        q.sync {
            let name = "\(kind)-\(Int64(Date().timeIntervalSince1970 * 1000))-\(Int.random(in: 0..<1_000_000)).json"
            let url = dir.appendingPathComponent(name)
            try? body.data(using: .utf8)?.write(to: url, options: .atomic)
            enforceBudgetLocked()
        }
    }

    /// Oldest-first pending files whose kind is in `kinds` (e.g. "em" or "e").
    func pending(kinds: String, limit: Int) -> [URL] {
        q.sync {
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey])) ?? []
            return files
                .filter { kinds.contains($0.lastPathComponent.first ?? "e") }
                .sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
                .prefix(limit)
                .map { $0 }
        }
    }

    func delete(_ url: URL) { q.sync { try? fm.removeItem(at: url) } }

    func clear() {
        q.sync {
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files { try? fm.removeItem(at: f) }
        }
    }

    private func enforceBudgetLocked() {
        var files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey, .fileSizeKey])) ?? []
        var total = files.reduce(Int64(0)) { $0 + Int64($1.fileSize ?? 0) }
        guard total > maxBytes else { return }
        files.sort { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) } // oldest first
        for f in files where total > maxBytes {
            total -= Int64(f.fileSize ?? 0)
            try? fm.removeItem(at: f)
        }
    }
}

private extension URL {
    var creationDate: Date? { (try? resourceValues(forKeys: [.creationDateKey]))?.creationDate }
    var fileSize: Int? { (try? resourceValues(forKeys: [.fileSizeKey]))?.fileSize }
}
