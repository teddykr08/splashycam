import AVFoundation
import UIKit
import Photos

struct Take {
    var dual = false
    var turn = 0
    var date = Date()
    var zoom: CGFloat = 1

    var videoOrientation: CGImagePropertyOrientation {
        turn == 0 ? .up : (turn > 0 ? .left : .right)
    }
}

enum Layout: String, CaseIterable {
    case stats, clean, bubble, reaction, original
    var split: Bool { self == .reaction || self == .stats }
}

struct Cut {
    var start: Double = 0, end: Double = 0
    var from: Double = 0, to: Double = 0
    var speed: Double = 1
    var duration: Double { end - start + max(0, to - from) * (1 / speed - 1) }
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
    var size: CGSize {
        if original { return take.turn == 0 ? CGSize(width: 1080, height: 1920) : CGSize(width: 1920, height: 1080) }
        return CGSize(width: 1080, height: 1920)
    }
    var upper: CGRect { CGRect(x: 0,y: 828,width: 1080,height: 1010) }
    var lower: CGRect { CGRect(x: 0,y: 78,width: 1080,height: 746) }

    func graphics() -> CIImage? {
        if original { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { canvas in
            let ctx = canvas.cgContext
            let green = UIColor(red: 0.19, green: 0.9, blue: 0.65, alpha: 1)
            func label(_ value: String, _ x: CGFloat, _ y: CGFloat, _ pt: CGFloat, _ color: UIColor = .white) {
                (value as NSString).draw(at: CGPoint(x:x,y:y), withAttributes: [
                    .font: UIFont.monospacedSystemFont(ofSize: pt, weight: .bold), .foregroundColor: color])
            }
            let stamp = take.date.formatted(.dateTime.month(.twoDigits).day(.twoDigits).year(.twoDigits).hour().minute())
            if layout.split {
                UIColor.black.setFill()
                ctx.fill(CGRect(x: 0,y: 0,width: 1080,height: 82))
                ctx.fill(CGRect(x: 0,y: 1842,width: 1080,height: 78))
                UIColor.systemRed.setFill()
                ctx.fillEllipse(in: CGRect(x: 32, y: 31, width: 18, height: 18))
                label("REC", 64, 20, 32)
                label(stamp, 610, 21, 30)
                label(layout.rawValue.uppercased(), 32, 1864, 28, green)
            }
            if layout == .stats {
                let metrics = [("DURATION",String(format:"%.1f s",cut.duration)),("START ZOOM",String(format:"%.1f×",take.zoom)),
                               ("ORIENTATION", take.turn == 0 ? "Portrait" : "Landscape"),
                               ("FILTER",options.look.rawValue),("SPEED",String(format:"%g×",cut.speed))]
                for (i, pair) in metrics.enumerated() {
                    let x = CGFloat(44 + (i%2)*516), y = CGFloat(1170 + i/2*214)
                    label(pair.0,x,y,29,.lightGray)
                    label(pair.1,x,y+43,64,i == 0 ? green : .white)
                }
            }
            let x: CGFloat = 660
            UIColor.black.withAlphaComponent(0.48).setFill()
            UIBezierPath(roundedRect: CGRect(x:x,y:1856,width:396,height:52),cornerRadius:16).fill()
            label("filmed on splashy cam", x+16,1864,28)
            if options.decoration {
                let d = options.ink.size * 10.8
                let center = layout.split ? size.height - upper.midY : 960
                UIImage(cgImage: options.ink.artwork()).draw(in: CGRect(x:540-d/2,y:center-d/2,width:d,height:d))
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
        composition.frameDuration = CMTime(value: 1, timescale: 30)
        composition.customVideoCompositorClass = ClipRenderer.self
        composition.instructions = [FrameRecipe(self, duration: total)]
        return (edit, composition)
    }

    func export(_ url: URL) async throws -> URL {
        let (source, composition) = try await make(url)
        guard let exporter = AVAssetExportSession(asset: source, presetName: AVAssetExportPresetHighestQuality) else { throw Failure("Cannot create export.") }
        let out = try Clips.destination()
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

    func save(_ url: URL) async throws -> URL {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
            throw Failure("Allow adding to Photos in Settings, then retry.")
        }
        let result = try await export(url)
        var plain: URL?
        do {
            if take.turn != 0 {
                var clean = self
                clean.original = true
                plain = try await clean.export(url)
            }
            let files = [result,plain].compactMap { $0 }
            try await PHPhotoLibrary.shared().performChanges {
                for file in files { PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: file, options: nil) }
            }
            if let plain { try? FileManager.default.removeItem(at:plain) }
            return result
        } catch {
            for file in [result,plain].compactMap({ $0 }) { try? FileManager.default.removeItem(at: file) }
            throw error
        }
    }
}

final class FrameRecipe: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let plan: Plan
    let overlay: CIImage?
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = false
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    let requiredSourceTrackIDs: [NSValue]?
    init(_ plan: Plan, duration: CMTime) {
        self.plan = plan
        overlay = plan.graphics()
        timeRange = CMTimeRange(start: .zero, duration: duration)
        requiredSourceTrackIDs = [NSNumber(value:1)]
    }
}

final class ClipRenderer: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let context = CIContext(options: [.cacheIntermediates:false])
    private let queue = DispatchQueue(label: "cam.render", qos: .userInitiated)
    var sourcePixelBufferAttributes: [String:any Sendable]? { [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA] }
    var requiredPixelBufferAttributesForRenderContext: [String:any Sendable] { sourcePixelBufferAttributes! }
    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async { [self] in
            autoreleasepool {
                guard let recipe = request.videoCompositionInstruction as? FrameRecipe,
                      let buffer = request.sourceFrame(byTrackID: 1),
                      let out = request.renderContext.newPixelBuffer() else {
                    request.finish(with: Failure("Missing video frame.")); return
                }
                let plan = recipe.plan
                let bounds = CGRect(origin: .zero, size: plan.size)
                func camera(_ pixel: CVPixelBuffer, front: Bool = false) -> CIImage {
                    let frame = CIImage(cvPixelBuffer: pixel)
                    let w = frame.extent.width / (plan.take.dual ? 2 : 1)
                    let rect = CGRect(x: front ? w : 0,y: 0,width: w,height: frame.extent.height)
                    let half = frame.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX,y: 0))
                    // The front connection already mirrors its portrait buffer.
                    // Both packed halves now share the same screen axes.
                    let corrected = half.oriented(plan.take.videoOrientation)
                    return plan.original ? corrected : plan.options.look.apply(corrected)
                }
                func fill(_ frame: CIImage, _ rect: CGRect) -> CIImage {
                    let scale = max(rect.width/frame.extent.width,rect.height/frame.extent.height)
                    let image = frame.transformed(by: CGAffineTransform(scaleX: scale,y: scale))
                    return image.transformed(by: CGAffineTransform(translationX: rect.midX-image.extent.midX,
                                                                    y: rect.midY-image.extent.midY)).cropped(to: rect)
                }
                let back = camera(buffer)
                var result = CIImage(color: .black).cropped(to: bounds)
                let layout = plan.layout
                if plan.original {
                    result = fill(back,bounds)
                } else if layout.split {
                    result = fill(back,plan.upper).composited(over: result)
                    if layout == .reaction && plan.take.dual {
                        result = fill(camera(buffer,front:true),plan.lower).composited(over: result)
                    }
                } else {
                    let rect = layout == .clean && plan.take.turn != 0 ? CGRect(x:0,y:455,width:1080,height:1010) : bounds
                    result = fill(back,rect).composited(over: result)
                    if layout == .bubble && plan.take.dual {
                        let circle = CGRect(x: bounds.maxX - 306, y: bounds.maxY - 306, width: 270, height: 270)
                        let mask = CIFilter(name:"CIRadialGradient",parameters:[
                            "inputCenter": CIVector(x:circle.midX,y:circle.midY), "inputRadius0":134, "inputRadius1":135,
                            "inputColor0":CIColor.white,"inputColor1":CIColor.black])!.outputImage!.cropped(to:circle)
                        let bubble = fill(camera(buffer,front:true),circle).applyingFilter("CIBlendWithMask", parameters:[
                            kCIInputMaskImageKey:mask,kCIInputBackgroundImageKey:result.cropped(to:circle)])
                        result = bubble.composited(over:result)
                    }
                }
                if let overlay = recipe.overlay { result = overlay.composited(over: result) }
                context.render(result, to: out)
                request.finish(withComposedVideoFrame: out)
            }
        }
    }
}
