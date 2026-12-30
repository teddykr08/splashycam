import AVFoundation
import UIKit
import Photos

enum Face: String, Codable, CaseIterable {
    case off = "Off", bubble = "Bubble", split = "Split"

    init(from decoder: Decoder) throws {
        // Older installs may have saved Hidden. Preserve their other settings.
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Face(rawValue: value) ?? .off
    }
}

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Clips {
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SplashyCapture")
    static func clear() { try? FileManager.default.removeItem(at: folder) }
    static func destination(recorded: Date? = nil, wide: Bool = false) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID().uuidString
        guard let recorded else { return folder.appendingPathComponent(id + ".mov") }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HHmmss"
        let kind = wide ? "Landscape" : "Vertical"
        let name = "Splashy Cam \(format.string(from: recorded)) \(kind) \(id.prefix(8)).mov"
        return folder.appendingPathComponent(name)
    }

}

// A single synchronized movie holds the two full images side by side.
// Exports use separate temporary files.
// All writer mutations happen on the same serial queue as the capture callbacks.
final class Movie {
    let url: URL
    let writer: AVAssetWriter
    let video: AVAssetWriterInput
    let audio: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    let bounds: CGRect
    let dual: Bool
    var started = false
    var failed = false

    private var take: Take
    private let metadataQueue = DispatchQueue(label: "cam.metadata", qos: .utility)
    private var lastCheckpoint = -Double.infinity
    private var dirty = false
    private var hasVideoInterval = false
    private var firstTime = CMTime.zero
    private let temporary: Bool
    init(width: Int, take: Take, temporary: Bool = false) throws {
        self.temporary = temporary
        self.take = take
        let dual = take.dual
        self.dual = dual
        let packedWidth = dual ? width * 2 : width
        let height = width * 16 / 9
        url = try temporary ? Clips.destination() : RecentClips.shared.begin(take)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.movieFragmentInterval = CMTime(seconds: 1, preferredTimescale: 600)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: packedWidth, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoMaxKeyFrameIntervalDurationKey: 1,
                AVVideoAverageBitRateKey: packedWidth * height * 12,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ])
        audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1, AVSampleRateKey: 48000
        ])
        audio.expectsMediaDataInRealTime = true
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: packedWidth, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ])
        guard writer.canAdd(video), writer.canAdd(audio) else { throw Failure("Recorder unavailable.") }
        writer.add(video)
        writer.add(audio)
        bounds = CGRect(x: 0, y: 0, width: width, height: height)
        guard writer.startWriting() else { throw writer.error ?? Failure("Cannot start recording.") }
    }

    // Aspect-fill from the draft, with the output origin in Core Image's lower left.
    private func fill(_ image: CIImage, _ rect: CGRect) -> CIImage {
        let s = max(rect.width/image.extent.width, rect.height/image.extent.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: s, y: s))
        return scaled.transformed(by: CGAffineTransform(translationX: rect.midX - scaled.extent.midX,
                                                        y: rect.midY - scaled.extent.midY)).cropped(to: rect)
    }

    @discardableResult
    func append(_ rear: CIImage, face: CIImage?, time: CMTime, context: CIContext, zoom: CGFloat? = nil) -> CVPixelBuffer? {
        guard video.isReadyForMoreMediaData else { return nil }
        if !started { firstTime = time; writer.startSession(atSourceTime: time); started = true }
        if let zoom, zoom != (take.scope?.changes.last?.factor ?? take.scope?.zoom) {
            dirty = true
            take.scope?.changes.append(.init(time: (time - firstTime).seconds, factor: zoom))
        }
        var buffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool,
              CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let buffer else { failed = true; return nil }
        var frame = fill(rear, bounds)
        if dual {
            let rect = bounds.offsetBy(dx: bounds.width, dy: 0)
            if face == nil && take.frontEnd == nil {
                take.frontEnd = (time - firstTime).seconds
                dirty = true
                lastCheckpoint = -Double.infinity
            }
            let second = face.map { fill($0, rect) } ?? CIImage(color: .black).cropped(to: rect)
            frame = second.composited(over: frame)
        }
        // Keep recovery metadata close to the last complete movie fragment.
        let elapsed = (time - firstTime).seconds
        if dirty && !temporary && elapsed - lastCheckpoint >= 1 {
            lastCheckpoint = elapsed
            dirty = false
            metadataQueue.async { [take, url] in try? Self.writeMetadata(take, at: url) }
        }
        context.render(frame, to: buffer)
        if !adaptor.append(buffer, withPresentationTime: time) { failed = true }
        else if time > firstTime { hasVideoInterval = true }
        return buffer
    }

    private static func writeMetadata(_ take: Take, at url: URL) throws {
        let metadata = url.deletingLastPathComponent().appendingPathComponent("take.json")
        try JSONEncoder().encode(take).write(to: metadata, options: .atomic)
    }

    struct EmptyTake: Error {}

    func finish(notice: String? = nil, _ completion: @escaping (Result<URL, Error>) -> Void) {
        // A tap before the second video timestamp has no playable interval.
        if !hasVideoInterval && !failed && writer.status == .writing {
            writer.cancelWriting()
            // This URL is still private to this writer, never a committed clip.
            try? FileManager.default.removeItem(at: temporary ? url : url.deletingLastPathComponent())
            completion(.failure(EmptyTake()))
            return
        }
        guard started, writer.status == .writing else {
            if writer.status == .writing { writer.cancelWriting() }
            completion(.failure(writer.error ?? Failure("No usable video. Try a longer clip or turn off the front camera.")))
            return
        }
        take.stopNotice = notice
        take.interrupted = notice != nil
        video.markAsFinished()
        audio.markAsFinished()
        writer.finishWriting { [self] in
            if writer.status == .completed { completion(Result {
                if temporary { return url }
                try metadataQueue.sync { try Self.writeMetadata(take, at: url) }
                return try RecentClips.shared.commit(url)
            }) }
            else { completion(.failure(writer.error ?? Failure("Recording failed."))) }
        }
    }
}
