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
    func list(now: Date = Date(), pending: Bool = false, protecting active: URL? = nil) throws -> [RecentClip] {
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
                if movie != active { try? files.removeItem(at: folder) }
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
            do {
                try await Self.repairSilentFragments(asset, duration: seconds)
                var take = clip.take
                take.stopNotice = "Recovered after interruption. The end may be missing."
                take.interrupted = true
                try JSONEncoder().encode(take).write(to: clip.id.appendingPathComponent("take.json"), options: .atomic)
                _ = try commit(clip.url)
            }
            catch { lastError = error }
        }
        if let lastError { throw lastError }
    }

    // If a microphone input never delivered samples, AVAssetWriter can omit its track
    // from moov but still emit empty track-2 entries in moof. AVFoundation then
    // stops after the first fragment. Only patch this exact empty header in a
    // separate copy. Never scan media bytes or move any sample offsets.
    private static func repairSilentFragments(_ asset: AVURLAsset, duration: Double) async throws {
        guard try await asset.loadTracks(withMediaType: .audio).isEmpty else { return }
        let url = asset.url
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        let length = try input.seekToEnd()
        let empty = Data([0,0,0,32, 116,114,97,102, 0,0,0,24, 116,102,104,100,
                          0,0,0,1, 0,0,0,2, 0,0,0,0, 0,0,0,0])
        var offsets = [UInt64]()
        func scan(_ start: UInt64, _ end: UInt64, fragment: Bool) throws {
            var cursor = start
            while end - cursor >= 8 {
                try input.seek(toOffset: cursor)
                guard let header = try input.read(upToCount: 8), header.count == 8 else { return }
                var size = header.prefix(4).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                var prefix: UInt64 = 8
                if size == 1 {
                    guard let extended = try input.read(upToCount: 8), extended.count == 8 else { return }
                    size = extended.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                    prefix = 16
                }
                guard size >= prefix, size <= end - cursor else { return }
                if !fragment && header.suffix(4).elementsEqual("moof".utf8) {
                    try scan(cursor + prefix, cursor + size, fragment: true)
                } else if fragment && size == 32 && header == empty.prefix(8),
                          try input.read(upToCount: 24) == empty.suffix(24) {
                    offsets.append(cursor + 4)
                }
                cursor += size
            }
        }
        try scan(0, length, fragment: false)
        guard !offsets.isEmpty else { return }
        let files = FileManager.default
        let copy = url.deletingLastPathComponent().appendingPathComponent("repair.mov")
        let modified = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        try? files.removeItem(at: copy)
        defer { try? files.removeItem(at: copy) }
        try files.copyItem(at: url, to: copy)
        let output = try FileHandle(forWritingTo: copy)
        do {
            defer { try? output.close() }
            for offset in offsets {
                try output.seek(toOffset: offset)
                try output.write(contentsOf: Data("free".utf8))
            }
            try output.synchronize()
        }
        let candidate = AVURLAsset(url: copy)
        guard let modified, try await candidate.load(.isPlayable),
              let video = try await candidate.loadTracks(withMediaType: .video).first,
              try await video.load(.timeRange).duration.seconds > duration else { return }
        try files.setAttributes([.modificationDate: modified], ofItemAtPath: copy.path)
        _ = try files.replaceItemAt(url, withItemAt: copy, options: .usingNewMetadataOnly)
    }

    static func availableBytes() -> Int64? {
        try? URL.applicationSupportDirectory.deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }
}

import Photos

extension RecentClip {
    var acknowledged: URL { id.appendingPathComponent("acknowledged") }
    var delivery: URL { id.appendingPathComponent("photos") }
    var status: String? { try? String(contentsOf: delivery, encoding: .utf8) }

    func interruptedPlan() async throws -> Plan {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw Failure("Missing video.")
        }
        let length = try await track.load(.timeRange).duration.seconds
        let appearance = take.appearance ?? Options()
        return Plan(take: take, options: appearance, layout: take.initialLayout,
                    cut: Cut(end: length), wideOverride: appearance.exportWide, full: take.initialFull,
                    handheldCrosshair: take.scope == nil && appearance.decoration)
    }

    // Add-only access cannot look up an asset after a process kill. Record the
    // handoff before submitting and never silently replay an uncertain import.
    func deliver() async throws {
        guard !FileManager.default.fileExists(atPath: delivery.path) else { return }
        let plan = try await interruptedPlan()
        let main = try await plan.export(url)
        defer { try? FileManager.default.removeItem(at: main) }
        var files = [main]
        defer { for file in files.dropFirst() { try? FileManager.default.removeItem(at: file) } }
        if plan.options.saveCleanCopy {
            try await plan.saveCleanCopy(url) { copy in
                let staged = try Clips.destination()
                try FileManager.default.moveItem(at: copy, to: staged)
                files.append(staged)
            }
        }
        try Task.checkCancellation()
        let imports = files
        try "submitting".write(to: delivery, atomically: true, encoding: .utf8)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for file in imports {
                    PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: file, options: nil)
                }
            }
        } catch {
            try FileManager.default.removeItem(at: delivery)
            throw error
        }
        try "saved".write(to: delivery, atomically: true, encoding: .utf8)
    }
}
