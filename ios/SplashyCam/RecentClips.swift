import AVFoundation
import Foundation

struct RecentClip: Identifiable {
    let id: URL
    let take: Take
    let expires: Date
    var url: URL { id.appendingPathComponent("original.mov") }
}

// The directory is the commit unit. A crash leaves either a pending take with
// its capture metadata or a complete one. Neither lives in Clips.folder.
struct RecentClips {
    static let shared = RecentClips(root: URL.applicationSupportDirectory.appendingPathComponent("RecentClips"))
    static let lifetime: TimeInterval = 48 * 3600
    let root: URL
    private let files = FileManager.default

    private var targetFile: URL { root.appendingPathComponent("target.txt") }

    func loadTarget() -> String {
        (try? String(contentsOf: targetFile, encoding: .utf8)) ?? ""
    }

    func saveTarget(_ name: String) throws {
        if name.isEmpty {
            if files.fileExists(atPath: targetFile.path) { try files.removeItem(at: targetFile) }
            return
        }
        try prepareDirectory()
        try name.write(to: targetFile, atomically: true, encoding: .utf8)
    }

    private func prepareDirectory() throws {
        var directory = root
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
    }

    func begin(_ take: Take) throws -> URL {
        try prepareDirectory()
        let pending = root.appendingPathComponent("pending-" + UUID().uuidString)
        try files.createDirectory(at: pending, withIntermediateDirectories: false)
        try JSONEncoder().encode(take).write(to: pending.appendingPathComponent("take.json"), options: .atomic)
        return pending.appendingPathComponent("original.mov")
    }

    func commit(_ movie: URL) throws -> URL {
        let pending = movie.deletingLastPathComponent()
        let target = root.appendingPathComponent(String(pending.lastPathComponent.dropFirst("pending-".count)))
        try files.moveItem(at: pending, to: target)
        return target.appendingPathComponent(movie.lastPathComponent)
    }

    func delete(_ clip: RecentClip) throws {
        try files.removeItem(at: clip.id)
    }

    // Use the last write to the original, never the time of recovery or playback.
    // Even unreadable fragments expire. Never discard a file on a transient read error.
    func list(now: Date = Date(), pending: Bool = false) throws -> [RecentClip] {
        guard files.fileExists(atPath: root.path) else { return [] }
        let folders = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        var clips = [RecentClip]()
        for folder in folders {
            let name = folder.lastPathComponent
            let writing = name.hasPrefix("pending-")
            guard UUID(uuidString: writing ? String(name.dropFirst("pending-".count)) : name) != nil else { continue }
            let movie = folder.appendingPathComponent("original.mov")
            let timestamp = files.fileExists(atPath: movie.path) ? movie : folder
            guard let modified = try? timestamp.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
            let expires = modified.addingTimeInterval(Self.lifetime)
            if expires <= now {
                try? files.removeItem(at: folder)
                continue
            }
            guard writing == pending, timestamp == movie,
                  let data = try? Data(contentsOf: folder.appendingPathComponent("take.json")),
                  let take = try? JSONDecoder().decode(Take.self, from: data) else { continue }
            clips.append(RecentClip(id: folder, take: take, expires: expires))
        }
        return clips.sorted { $0.expires > $1.expires }
    }

    // Run before enabling capture so no candidate belongs to a live writer.
    func recover() async throws {
        var lastError: Error?
        for clip in try list(pending: true) {
            let asset = AVURLAsset(url: clip.url)
            guard (try? await asset.load(.isPlayable)) == true,
                  let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let seconds = try? await track.load(.timeRange).duration.seconds,
                  seconds.isFinite, seconds > 0 else { continue }
            do { _ = try commit(clip.url) }
            catch { lastError = error }
        }
        if let lastError { throw lastError }
    }

    static func availableBytes() -> Int64? {
        try? URL.applicationSupportDirectory.deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }
}
