import AVFoundation
import UIKit
import SwiftUI
import Photos

struct Take: Codable {
    var dual = false
    var turn = 0
    var date = Date()
    var zoom: CGFloat = 1
    var targetName: String?
    var scope: ScopeRecording?
    var frontEnd: Double?
    var appearance: Options?
    var stopNotice: String?
    var interrupted: Bool?

    // Early review builds used a transient fill override. Accept it if present in a sidecar.
    var fillOverride: Bool?
    var initialFull: Bool { scope == nil || (appearance?.exportFull ?? (fillOverride != nil)) }

    var initialLayout: Layout {
        if let choice = appearance?.exportLayout, choice != .original {
            return choice.fullFramePreview || (dual && frontEnd != 0) ? choice : .clean
        }
        guard dual, frontEnd != 0 else { return .stats }
        return (scope == nil ? appearance?.face : appearance?.scopeLayout) == .split ? .reaction : .bubble
    }

    var videoOrientation: CGImagePropertyOrientation {
        turn == 0 ? .up : (turn > 0 ? .left : .right)
    }
}

enum StatsTime {
    static func stamp(_ date: Date) -> String {
        date.formatted(.dateTime.month(.twoDigits).day(.twoDigits).year(.twoDigits).hour().minute().second())
    }

    static func timer(_ seconds: Double) -> String {
        let tenths = Int(max(0, seconds) * 10)
        return String(format: "%02d:%02d:%02d.%d", tenths / 36000, tenths / 600 % 60,
                      tenths / 10 % 60, tenths % 10)
    }
}

enum Layout: String, CaseIterable, Codable {
    case stats, clean, bubble, reaction, original
    var usesStats: Bool { self == .stats || self == .reaction || self == .bubble }
    var split: Bool { self == .reaction }
    var fullFramePreview: Bool { self == .stats || self == .clean }
}

struct Cut: Equatable {
    var start: Double = 0, end: Double = 0
    var from: Double = 0, to: Double = 0
    var speed: Double = 1
    var duration: Double { end - start + max(0, to - from) * (1 / speed - 1) }
    func speed(at recordedTime: Double) -> Double {
        recordedTime >= from && recordedTime < to ? speed : 1
    }
    func range(_ a: Double, _ b: Double) -> CMTimeRange {
        CMTimeRange(start: CMTime(seconds: a, preferredTimescale: 60000),
                    end: CMTime(seconds: b, preferredTimescale: 60000))
    }
}

struct Plan {
    var take: Take
    var options: Options
    var layout: Layout
    var cut: Cut
    var original = false
    var wideOverride: Bool?
    var full = false
    var ending: Ending?
    var scoped: Bool { take.scope != nil && !original && !full }
    var wide: Bool { original ? take.turn != 0 : wideOverride ?? (take.scope == nil && take.turn != 0) }
    var switchedFormat: Bool { wide != (take.turn != 0) }
    var handheldCrosshair = false
    var hasFace: Bool { take.dual && cut.start < (take.frontEnd ?? .infinity) }
    var size: CGSize { wide ? CGSize(width: 1920, height: 1080) : CGSize(width: 1080, height: 1920) }
    // Split reserves a separate footer for the metrics and credit.
    var upper: CGRect {
        wide ? CGRect(x: 0, y: 300, width: 1120, height: 780)
             : CGRect(x: 0, y: 912, width: 1080, height: 1008)
    }
    var lower: CGRect {
        wide ? CGRect(x: 1124, y: 300, width: 796, height: 596)
             : CGRect(x: 0, y: 300, width: 1080, height: 608)
    }
    var rearPanel: CGRect { !original && layout.split ? upper : CGRect(origin: .zero, size: size) }

    // Draw every HUD layer in recording coordinates, then fit it exactly like the video.
    // Split has its own two panels and a dedicated metrics footer.
    var hudPlan: Plan {
        guard switchedFormat, !layout.split else { return self }
        var native = self
        native.wideOverride = take.turn != 0
        return native
    }

    var hudTransform: CGAffineTransform {
        let source = hudPlan.size
        let scale = min(size.width / source.width, size.height / source.height)
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                 tx: (size.width - source.width * scale) / 2,
                                 ty: (size.height - source.height * scale) / 2)
    }

    // Movie stores each camera as 9:16. Calibration is angular, so the
    // normalized shift is identical at every recording resolution and zoom.
    var aim: CGPoint {
        let panel = rearPanel
        let center = CGPoint(x: panel.midX, y: panel.midY)
        guard full, let scope = take.scope else { return center }
        let sensor = CGSize(width: 1080, height: 1920)
        let shift = scope.crop(size: sensor, turn: take.turn, seconds: cut.start).shift
        let turn = CGFloat(take.turn)
        let source = turn == 0 ? sensor : CGSize(width: sensor.height, height: sensor.width)
        let sx = panel.width / source.width, sy = panel.height / source.height
        let scale = min(sx, sy)
        // UIKit is top-down, Core Image is bottom-up.
        let dx = turn == 0 ? shift.x : turn * shift.y
        let dy = turn == 0 ? -shift.y : turn * shift.x
        return CGPoint(x: center.x + dx * scale, y: center.y + dy * scale)
    }

    static let statsCard = CGRect(x: 64, y: 1610, width: 952, height: 166)

    enum HUDLayer { case fixed, timer, clock }

    // The live canvas and movie compositor share these coordinates and type styles.
    func drawStats(_ layer: HUDLayer, elapsed: Double = 0, canvas: CGSize, standby: Bool = false) {
        let navy = UIColor(Color.navy)
        let cream = UIColor(Color.cream)
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setShadow(offset: CGSize(width: 2, height: 3), blur: 4, color: navy.cgColor)

        func text(_ string: String, in rect: CGRect, size: CGFloat, headline: Bool = false) {
            let font: UIFont = headline
                ? (UIFont(name: "Fredoka-Bold", size: size) ?? .systemFont(ofSize: size, weight: .bold))
                : .monospacedSystemFont(ofSize: size, weight: .bold)
            let value = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: cream])
            let bounds = value.size()
            let scale = min(1, rect.width / max(1, bounds.width))
            context.saveGState()
            context.translateBy(x: rect.midX, y: rect.midY)
            context.scaleBy(x: scale, y: scale)
            let origin = CGPoint(x: -bounds.width / 2, y: -bounds.height / 2)
            // Paint the fill last so overlapping strokes in Fredoka stay hidden.
            (string as NSString).draw(at: origin, withAttributes: [
                .font: font, .strokeColor: navy, .strokeWidth: 8
            ])
            context.setShadow(offset: .zero, blur: 0, color: nil)
            value.draw(at: origin)
            context.restoreGState()
        }

        let bottom = canvas.height - 1920
        switch layer {
        case .timer:
            guard options.timer else { return }
            let length = StatsTime.timer(elapsed)
            text(length, in: CGRect(x: canvas.width - 434, y: 90, width: 340, height: 80), size: 55)
            return
        case .clock:
            guard options.showTimestamp else { return }
            let stamp = StatsTime.stamp(take.date.addingTimeInterval(elapsed))
            text(stamp, in: CGRect(x: 92, y: bottom + 1762, width: 430, height: 78), size: 35)
            return
        case .fixed: break
        }

        if options.shows(.corners) {
            let corners = UIBezierPath()
            for x: CGFloat in [50, canvas.width - 50] {
                for y: CGFloat in [60, canvas.height - 60] {
                    corners.move(to: CGPoint(x: x, y: y + (y == 60 ? 74 : -74)))
                    corners.addLine(to: CGPoint(x: x, y: y))
                    corners.addLine(to: CGPoint(x: x + (x == 50 ? 74 : -74), y: y))
                }
            }
            corners.lineWidth = 8
            corners.lineCapStyle = .round
            cream.setStroke()
            corners.stroke()
        }
        if options.shows(.rec) {
            let dot = CGRect(x: 96, y: 112, width: 38, height: 38)
            if standby {
                cream.setStroke()
                context.setLineWidth(7)
                context.strokeEllipse(in: dot.insetBy(dx: 3.5, dy: 3.5))
            } else {
                UIColor.systemRed.setFill()
                context.fillEllipse(in: dot)
            }
            text("REC", in: CGRect(x: 148, y: 90, width: 116, height: 80), size: 58)
            if take.dual {
                text("②", in: CGRect(x: 278, y: 90, width: 66, height: 80), size: 54)
            }
        }

        var metrics: [(String, String)] = []
        if options.zoom { metrics.append(("START ZOOM", String(format: "%.2g×", take.zoom))) }
        if options.shows(.speed) { metrics.append(("SPEED", String(format: "%g×", cut.speed))) }
        if options.shows(.filter) { metrics.append(("FILTER", options.look.rawValue)) }
        if options.shows(.orientation) { metrics.append(("CAPTURED", take.turn == 0 ? "Portrait" : "Landscape")) }
        let card = Self.statsCard
        let width = (canvas.width - 2 * card.minX) / CGFloat(max(1, metrics.count))
        for (index, metric) in metrics.enumerated() {
            let x = card.minX + CGFloat(index) * width + 10
            let y = bottom + card.minY
            text(metric.0, in: CGRect(x: x, y: y + 21, width: width - 20, height: 50), size: 31)
            text(metric.1, in: CGRect(x: x, y: y + 69, width: width - 20, height: 72), size: 50, headline: true)
        }
        text("filmed on splashy cam", in: CGRect(x: canvas.width - 518, y: bottom + 1762, width: 426, height: 78),
             size: 38, headline: true)
    }

    // Map edited playback back to the recording clock, including trims and slow motion.
    func recordedSeconds(at time: Double) -> Double {
        if original { return cut.start + time }
        let slowStart = cut.from - cut.start
        let slowed = min(max(0, time - slowStart), max(0, cut.to - cut.from) / cut.speed)
        return cut.start + time + slowed * (cut.speed - 1)
    }

    // Render just the small label. The same patches are used in review and Photos.
    func targetLabel(transparent: Bool = false) -> UIImage? {
        guard !original, let name = take.targetName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        let text = "TARGET: " + name
        let maxWidth: CGFloat = 700
        let font = UIFont(name: "Fredoka-Bold", size: 35) ?? .boldSystemFont(ofSize: 35)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let label = NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: UIColor(Color.cream), .paragraphStyle: style
        ])
        let box = CGSize(width: min(maxWidth, ceil(label.size().width) + 36), height: 56)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: box, format: format).image { _ in
            if transparent {
                UIGraphicsGetCurrentContext()?.setShadow(offset: CGSize(width: 1, height: 2), blur: 3, color: UIColor.black.cgColor)
            } else {
                UIColor(Color.navy).withAlphaComponent(0.82).setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: box), cornerRadius: 17).fill()
            }
            label.draw(in: CGRect(x: 18, y: floor((box.height - font.lineHeight) / 2),
                                  width: box.width - 36, height: ceil(font.lineHeight) + 2))
        }
    }

    var targetOrigin: CGPoint {
        layout.usesStats ? CGPoint(x: 90, y: 184) : CGPoint(x: 32, y: 32)
    }

    func timestamp(elapsed: Double, endingFrame: Bool = false) -> CIImage {
        let stats = layout.usesStats && !original && !endingFrame
        let box = CGSize(width: 446, height: 78)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: box, format: format).image { canvas in
            let context = canvas.cgContext
            if stats {
                context.translateBy(x: -84, y: 158 - size.height)
                drawStats(.clock, elapsed: elapsed, canvas: size)
                return
            }
            let label = NSAttributedString(string: StatsTime.stamp(take.date.addingTimeInterval(elapsed)), attributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 28, weight: .bold),
                .foregroundColor: UIColor(Color.cream)
            ])
            let bounds = label.size()
            let scale = min(1, (box.width - 16) / max(1, bounds.width))
            context.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: UIColor.black.cgColor)
            context.translateBy(x: 8, y: box.height / 2)
            context.scaleBy(x: scale, y: scale)
            label.draw(at: CGPoint(x: 0, y: -bounds.height / 2))
        }
        return CIImage(cgImage: image.cgImage!).transformed(by:
            CGAffineTransform(translationX: stats ? 84 : 82, y: stats ? 80 : 79))
    }

    var bubbleRect: CGRect { hudPlan.nativeBubbleRect.applying(hudTransform) }

    private var nativeBubbleRect: CGRect {
        // Leave the timer above the face and the metrics below it.
        if take.scope != nil {
            let picture = rearPanel
            return CGRect(x: picture.maxX - 292,
                          y: picture.maxY - 488, width: 216, height: 216)
        }
        return CGRect(x: size.width - 360, y: size.height - 528, width: 270, height: 270)
    }

    func targetBadge() -> CIImage? {
        guard let label = targetLabel(), let image = label.cgImage else { return nil }
        return CIImage(cgImage: image).transformed(by: CGAffineTransform(
            translationX: targetOrigin.x, y: size.height - targetOrigin.y - label.size.height))
    }

    func timerPatch(elapsed: Double) -> CIImage {
        let rect = CGRect(x: size.width - 450, y: 76, width: 372, height: 108)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: rect.size, format: format).image { canvas in
            canvas.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
            drawStats(.timer, elapsed: elapsed, canvas: size)
        }
        return CIImage(cgImage: image.cgImage!).transformed(by:
            CGAffineTransform(translationX: rect.minX, y: size.height - rect.maxY))
    }

    func graphics() -> CIImage? {
        if original { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { canvas in
            if layout.usesStats {
                drawStats(.fixed, canvas: size)
                if layout == .bubble && take.dual {
                    let ring = UIBezierPath(ovalIn: CGRect(x: bubbleRect.minX, y: size.height - bubbleRect.maxY,
                                                           width: bubbleRect.width, height: bubbleRect.height))
                    UIColor(Color.navy).setStroke()
                    ring.lineWidth = 12
                    ring.stroke()
                    UIColor(Color.cream).setStroke()
                    ring.lineWidth = 6
                    ring.stroke()
                }
            } else {
                let box = CGRect(x: size.width - 486, y: size.height - 146, width: 396, height: 56)
                UIColor(Color.navy).withAlphaComponent(0.82).setFill()
                UIBezierPath(roundedRect: box, cornerRadius: 17).fill()
                ("filmed on splashy cam" as NSString).draw(at: CGPoint(x: box.minX + 16, y: box.minY + 10),
                    withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 28, weight: .bold),
                                     .foregroundColor: UIColor(Color.cream)])
            }
            if options.decoration && (take.scope != nil || handheldCrosshair) {
                let d = options.ink.size * 10.8
                let point = aim
                let panel = rearPanel
                canvas.cgContext.clip(to: CGRect(x: panel.minX, y: size.height - panel.maxY,
                                                 width: panel.width, height: panel.height))
                UIImage(cgImage: options.ink.artwork()).draw(in: CGRect(
                    x: point.x - d/2, y: size.height - point.y - d/2, width: d, height: d))
            }
        }
        return CIImage(cgImage: picture.cgImage!)
    }

    func make(_ url: URL) async throws -> (AVMutableComposition, AVMutableVideoComposition) {
        let src = AVURLAsset(url: url)
        let edit = AVMutableComposition()
        let selected = cut.range(cut.start, cut.end)
        guard selected.duration.seconds > 0, let video = try await src.loadTracks(withMediaType: .video).first,
              let first = edit.addMutableTrack(withMediaType: .video, preferredTrackID: 1) else { throw Failure("Cannot read the recording.") }
        try first.insertTimeRange(selected, of: video, at: .zero)
        if let audio = try await src.loadTracks(withMediaType: .audio).first {
            let sound = CMTimeRangeGetIntersection(selected, otherRange: try await audio.load(.timeRange))
            if sound.duration.seconds > 0 {
                guard let track = edit.addMutableTrack(withMediaType: .audio, preferredTrackID: 2) else { throw Failure("Cannot create the audio track.") }
                try track.insertTimeRange(sound, of: audio, at: sound.start - selected.start)
            }
        }
        if cut.speed != 1 && !original {
            let slow = cut.range(cut.from - cut.start, cut.to - cut.start)
            edit.scaleTimeRange(slow, toDuration: CMTimeMultiplyByFloat64(slow.duration, multiplier: 1 / cut.speed))
        }
        let total = try await edit.load(.duration)
        let composition = AVMutableVideoComposition()
        composition.renderSize = size
        let rate = try await video.load(.nominalFrameRate)
        composition.frameDuration = CMTime(value: 1, timescale: rate > 45 && (original || cut.speed == 1) ? 60 : 30)
        composition.customVideoCompositorClass = ClipRenderer.self
        var instructions = [FrameRecipe(self, duration: total)]
        if let ending, !original {
            try ending.append(to: edit, at: total)
            instructions.append(FrameRecipe(self, duration: Ending.splash + ending.range.duration, start: total))
        }
        composition.instructions = instructions
        return (edit, composition)
    }

    func export(_ url: URL) async throws -> URL {
        let (source, composition) = try await make(url)
        guard let exporter = AVAssetExportSession(asset: source, presetName: AVAssetExportPresetHighestQuality) else { throw Failure("Cannot create export.") }
        let out = try Clips.destination(recorded: take.date, wide: wide)
        exporter.videoComposition = composition
        exporter.timeRange = CMTimeRange(start: .zero, duration: try await source.load(.duration))
        exporter.audioTimePitchAlgorithm = .timeDomain
        exporter.outputFileType = .mov
        exporter.outputURL = out
        do {
            if #available(iOS 18, *) { try await exporter.export(to: out, as: .mov) }
            else {
                await exporter.export()
                guard exporter.status == .completed else { throw exporter.error ?? Failure("Export failed.") }
            }
            return out
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw error
        }
    }

    struct SavedClip {
        let file: URL
        let missingCleanCopy: Bool
    }

    enum SaveError: Error { case photosDenied }

    private static func addToPhotos(_ file: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: file, options: nil)
        }
    }

    // A completed primary save must never be retried because the optional copy failed.
    func save(_ url: URL) async throws -> SavedClip {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
            throw SaveError.photosDenied
        }
        return try await saveCopies(url, add: Self.addToPhotos)
    }

    func retryCleanCopy(_ url: URL) async throws {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
            throw SaveError.photosDenied
        }
        try await saveCleanCopy(url, add: Self.addToPhotos)
    }

    func saveCleanCopy(_ url: URL, add: (URL) async throws -> Void) async throws {
        var plain = self
        plain.original = true
        let copy = try await plain.export(url)
        defer { try? FileManager.default.removeItem(at: copy) }
        try await add(copy)
    }

    func saveCopies(_ url: URL, add: (URL) async throws -> Void) async throws -> SavedClip {
        if let bytes = RecentClips.availableBytes(), bytes < 150_000_000 {
            throw Failure("Free up space on your iPhone, then try saving again.")
        }
        let result = try await export(url)
        do {
            try await add(result)
        } catch {
            try? FileManager.default.removeItem(at: result)
            throw error
        }
        if options.saveCleanCopy {
            do { try await saveCleanCopy(url, add: add) }
            catch { return SavedClip(file: result, missingCleanCopy: true) }
        }
        return SavedClip(file: result, missingCleanCopy: false)
    }
}

final class FrameRecipe: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let plan: Plan
    let overlay: CIImage?
    let rearOverlay: CIImage?
    let normalOverlay: CIImage?
    let normalRearOverlay: CIImage?
    let target: CIImage?
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening: Bool
    let trackID: CMPersistentTrackID
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    let requiredSourceTrackIDs: [NSValue]?
    init(_ plan: Plan, duration: CMTime, start: CMTime = .zero) {
        trackID = start == .zero ? 1 : 3
        containsTweening = trackID == 3
        self.plan = plan
        let hud = plan.hudPlan
        func placed(_ image: CIImage?) -> CIImage? {
            image?.transformed(by: plan.hudTransform)
        }
        if trackID == 3 {
            var clean = hud
            clean.layout = .clean
            clean.options.decoration = false
            overlay = placed(clean.graphics())
        } else {
            overlay = placed(hud.graphics())
        }
        if trackID == 1 && plan.take.frontEnd != nil && plan.layout.usesStats && !plan.original {
            var rear = hud
            if !plan.layout.split { rear.layout = .stats }
            rear.take.dual = false
            rearOverlay = placed(rear.graphics())
        } else { rearOverlay = nil }
        // Build the two speed labels once, even when the front feed cuts out mid-clip.
        if trackID == 1 && plan.layout.usesStats && plan.cut.speed != 1 && plan.options.shows(.speed) {
            var normal = hud
            normal.cut.speed = 1
            normalOverlay = placed(normal.graphics())
            if rearOverlay != nil {
                normal.take.dual = false
                if !plan.layout.split { normal.layout = .stats }
                normalRearOverlay = placed(normal.graphics())
            } else { normalRearOverlay = nil }
        } else {
            normalOverlay = nil
            normalRearOverlay = nil
        }
        target = placed(hud.targetBadge())
        timeRange = CMTimeRange(start: start, duration: duration)
        requiredSourceTrackIDs = [NSNumber(value:trackID)]
    }
}

final class ClipRenderer: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let context = CIContext(options: [.cacheIntermediates:false])
    private let queue = DispatchQueue(label: "cam.render", qos: .userInitiated)
    // Accessed only on the serial render queue. Repaint just the changing digits.
    private weak var lastRecipe: FrameRecipe?
    private var timer: (tick: Int, image: CIImage)?
    private var clock: (second: Int, image: CIImage)?

    private func timedHUD(_ recipe: FrameRecipe, at time: Double, over image: CIImage) -> CIImage {
        let plan = recipe.plan

        if lastRecipe !== recipe {
            lastRecipe = recipe
            timer = nil
            clock = nil
        }
        let elapsed = plan.recordedSeconds(at: time)
        var result = image
        if recipe.trackID == 1 && plan.layout.usesStats && !plan.original && plan.options.timer {
            let tick = Int(elapsed * 10)
            if timer?.tick != tick { timer = (tick, plan.hudPlan.timerPatch(elapsed: elapsed).transformed(by: plan.hudTransform)) }
            if let timer { result = timer.image.composited(over: result) }
        }
        if !plan.original && plan.options.showTimestamp {
            let second = Int(plan.take.date.timeIntervalSince1970 + elapsed)
            if clock?.second != second { clock = (second, plan.hudPlan.timestamp(elapsed: elapsed, endingFrame: recipe.trackID == 3)
                    .transformed(by: plan.hudTransform)) }
            if let clock { result = clock.image.composited(over: result) }
        }
        return result
    }

    var sourcePixelBufferAttributes: [String:any Sendable]? { [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA] }
    var requiredPixelBufferAttributesForRenderContext: [String:any Sendable] { sourcePixelBufferAttributes! }
    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async { [self] in
            autoreleasepool {
                guard let recipe = request.videoCompositionInstruction as? FrameRecipe,
                      let buffer = request.sourceFrame(byTrackID: recipe.trackID),
                      let out = request.renderContext.newPixelBuffer() else {
                    request.finish(with: Failure("Missing video frame.")); return
                }
                let plan = recipe.plan
                let rearOnly = recipe.rearOverlay != nil &&
                    plan.recordedSeconds(at: request.compositionTime.seconds) >= (plan.take.frontEnd ?? .infinity)
                // Keep take.dual true for unpacking the original frame.
                let bounds = CGRect(origin: .zero, size: plan.size)
                func camera(_ pixel: CVPixelBuffer, front: Bool = false) -> CIImage {
                    let frame = CIImage(cvPixelBuffer: pixel)
                    let w = frame.extent.width / (plan.take.dual ? 2 : 1)
                    let rect = CGRect(x: front ? w : 0,y: 0,width: w,height: frame.extent.height)
                    let half = frame.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX,y: 0))
                    // The front connection already mirrors its portrait buffer.
                    // Both packed halves now share the same screen axes.
                    let source: CIImage
                    if !front, plan.scoped, let scope = plan.take.scope {
                        let crop = scope.crop(size: half.extent.size, turn: plan.take.turn,
                                              seconds: plan.recordedSeconds(at: request.compositionTime.seconds))
                        source = half.cropped(to: crop.window(from: half.extent, portraitExport: plan.take.turn == 0))
                    } else {
                        source = half
                    }
                    let corrected = source.oriented(plan.take.videoOrientation)
                    return plan.original ? corrected : plan.options.look.apply(corrected)
                }
                func fill(_ frame: CIImage, _ rect: CGRect) -> CIImage {
                    let scale = max(rect.width/frame.extent.width,rect.height/frame.extent.height)
                    let image = frame.transformed(by: CGAffineTransform(scaleX: scale,y: scale), highQualityDownsample: scale < 1)
                    return image.transformed(by: CGAffineTransform(translationX: rect.midX - image.extent.midX,
                                                                    y: rect.midY - image.extent.midY)).cropped(to: rect)
                }
                // Preserve the full field of view when the requested aspect differs.
                // Only the soft background fills the unused canvas.
                func fit(_ frame: CIImage, _ rect: CGRect) -> CIImage {
                    let k = min(rect.width / frame.extent.width, rect.height / frame.extent.height)
                    let scaled = frame.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: k < 1)
                    let centered = scaled.transformed(by: CGAffineTransform(
                        translationX: rect.midX - scaled.extent.midX, y: rect.midY - scaled.extent.midY))
                    if abs(centered.extent.width - rect.width) < 0.01 &&
                       abs(centered.extent.height - rect.height) < 0.01 { return centered.cropped(to: rect) }
                    let soft = fill(frame, rect).clampedToExtent()
                        .applyingGaussianBlur(sigma: 32).cropped(to: rect)
                        .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.18])
                    return centered.composited(over: soft).cropped(to: rect)
                }
                if recipe.trackID == 3 {
                    let elapsed = request.compositionTime - recipe.timeRange.start
                    var result: CIImage
                    if elapsed < Ending.splash {
                        result = Ending.burst(size: plan.size, progress: max(0, elapsed.seconds / Ending.splash.seconds))
                    } else {
                        let face = CIImage(cvPixelBuffer: buffer).oriented(plan.take.videoOrientation)
                        if plan.layout.split {
                            let soft = fill(face, bounds).clampedToExtent().applyingGaussianBlur(sigma: 32)
                                .cropped(to: bounds).applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.22])
                            result = (plan.switchedFormat ? fit(face, plan.upper) : fill(face, plan.upper)).composited(over: soft)
                        } else {
                            result = fit(face, bounds)
                        }
                    }
                    if let overlay = recipe.overlay { result = overlay.composited(over: result) }
                    result = timedHUD(recipe, at: request.compositionTime.seconds, over: result)
                    context.render(result, to: out)
                    request.finish(withComposedVideoFrame: out)
                    return
                }
                let back = camera(buffer)
                let panel = plan.rearPanel
                var result: CIImage
                if plan.scoped && plan.switchedFormat {
                    // Reproduce the original Scope framing before fitting it into the new canvas.
                    // A calibrated landscape window can be nearly square.
                    let aspect: CGFloat = plan.take.turn == 0 ? 9.0 / 16 : 16.0 / 9
                    let extent = back.extent
                    let width = min(extent.width, extent.height * aspect)
                    let height = width / aspect
                    let native = extent.insetBy(dx: (extent.width - width) / 2, dy: (extent.height - height) / 2)
                    result = fit(back.cropped(to: native), panel)
                } else {
                    result = plan.scoped ? fill(back, panel) : fit(back, panel)
                }
                if !plan.original && plan.layout.split {
                    let base = CIImage(color: CIColor(red: 0.04, green: 0.11, blue: 0.18)).cropped(to: bounds)
                    result = result.composited(over: base)
                    let front: CIImage
                    if rearOnly || !plan.take.dual {
                        // Keep the rear shot locked when front capture ends.
                        front = fill(back, plan.lower).clampedToExtent().applyingGaussianBlur(sigma: 32)
                            .cropped(to: plan.lower).applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.18])
                    } else {
                        let face = camera(buffer, front: true)
                        front = plan.take.turn == 0 || plan.switchedFormat ? fit(face, plan.lower) : fill(face, plan.lower)
                    }
                    result = front.composited(over: result)
                } else if !plan.original && plan.layout == .bubble && plan.take.dual && !rearOnly {
                    let circle = plan.bubbleRect
                    let mask = CIFilter(name:"CIRadialGradient",parameters:[
                        "inputCenter": CIVector(x:circle.midX,y:circle.midY), "inputRadius0":circle.width/2 - 1, "inputRadius1":circle.width/2,
                        "inputColor0":CIColor.white,"inputColor1":CIColor.black])!.outputImage!.cropped(to:circle)
                    let bubble = fill(camera(buffer,front:true),circle).applyingFilter("CIBlendWithMask", parameters:[
                        kCIInputMaskImageKey:mask,kCIInputBackgroundImageKey:result.cropped(to:circle)])
                    result = bubble.composited(over:result)
                }
                let seconds = plan.recordedSeconds(at: request.compositionTime.seconds)
                let normal = plan.cut.speed(at: seconds) == 1
                let regular = rearOnly ? recipe.rearOverlay : recipe.overlay
                let normalSpeed = rearOnly ? recipe.normalRearOverlay : recipe.normalOverlay
                if let overlay = normal ? (normalSpeed ?? regular) : regular {
                    result = overlay.composited(over: result)
                }
                if let target = recipe.target { result = target.composited(over: result) }
                result = timedHUD(recipe, at: request.compositionTime.seconds, over: result)
                context.render(result, to: out)
                request.finish(withComposedVideoFrame: out)
            }
        }
    }
}
