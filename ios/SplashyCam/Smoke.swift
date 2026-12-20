#if DEBUG && targetEnvironment(simulator)
import AVFoundation
import CoreImage
import UIKit

enum Smoke {
    // Asymmetric portrait test buffers exercise the very same viewfinder
    // transform as the live feeds. The circle must stay circular in each pane.
    static func preview(front: Bool, turn: Int) -> PreviewFeed {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 360, height: 640)
        let frame = UIGraphicsImageRenderer(size: size, format: format).image { canvas in
            let c = canvas.cgContext
            c.translateBy(x: 180, y: 320)
            c.rotate(by: CGFloat(turn) * .pi / 2)
            let color = front ? UIColor(red: 0.11, green: 0.45, blue: 0.58, alpha: 1)
                              : UIColor(red: 0.13, green: 0.19, blue: 0.26, alpha: 1)
            c.setFillColor(color.cgColor)
            c.fill(CGRect(x: -320, y: -320, width: 640, height: 640))
            c.setStrokeColor(UIColor.white.withAlphaComponent(0.6).cgColor)
            c.setLineWidth(3)
            c.strokeEllipse(in: CGRect(x: -70, y: -70, width: 140, height: 140))
            let label = (front ? "FRONT" : "REAR") as NSString
            let style: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 20), .foregroundColor: UIColor.white]
            label.draw(at: CGPoint(x: -label.size(withAttributes: style).width / 2, y: -106), withAttributes: style)
            c.setFillColor(UIColor.orange.cgColor)
            c.fillEllipse(in: CGRect(x: -8, y: -78, width: 16, height: 16))
        }
        return PreviewFeed(image: frame.cgImage)
    }

    @MainActor static func run(_ model: CameraModel) async {
        let report = FileManager.default.temporaryDirectory.appendingPathComponent("check.txt")
        do {
            var lift = Lift()
            for _ in 0..<10 { precondition(!lift.update(y: -1, recording: false)) }
            for _ in 0..<4 { precondition(!lift.update(y: -0.3, recording: false)) }
            for i in 0..<4 { precondition(lift.update(y: -1, recording: false) == (i == 3)) }
            for i in 0..<4 { precondition(lift.update(y: -0.2, recording: true) == (i == 3)) }
            let movie = try Movie(width: 720, dual: true)
            let context = CIContext()
            let quick = CommandLine.arguments.contains("-quick")
            // A green patch right of center in each portrait buffer must move
            // above/below both pane centers for opposite landscape rotations.
            func marked(_ image: CIImage) -> CIImage {
                guard !quick else { return image }
                return CIImage(color: CIColor(red: 0, green: 1, blue: 0))
                    .cropped(to: CGRect(x: 476, y: 616, width: 48, height: 48))
                    .composited(over: image)
            }
            let face = marked(CIImage(color: CIColor(red: 1, green: 0.45, blue: 0.1)).cropped(to: movie.bounds))
            for i in 0...60 {
                while !movie.video.isReadyForMoreMediaData {
                    if movie.writer.status == .failed { throw Failure("Writer failed.") }
                    try await Task.sleep(for: .milliseconds(5))
                }
                let bg = CIImage(color: CIColor(red: 0.03, green: CGFloat(i)/100, blue: 0.65)).cropped(to: movie.bounds)
                movie.append(marked(bg), face: face, time: CMTime(value: Int64(i), timescale: 30), context: context)
            }
            let source: URL = try await withCheckedThrowingContinuation { c in movie.finish { c.resume(with: $0) } }
            // Add a generated tone to exercise audio retiming without using a microphone.
            let audioURL = Clips.folder.appendingPathComponent("tone.caf")
            let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
            let samples = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 96000)!
            samples.frameLength = 96000
            for n in 0..<96000 { samples.floatChannelData![0][n] = Float(0.05 * sin(Double(n)*0.05)) }
            do {
                let file = try AVAudioFile(forWriting: audioURL, settings: format.settings)
                try file.write(from:samples)
            }
            let mix = AVMutableComposition()
            let media = AVURLAsset(url:source), tone = AVURLAsset(url:audioURL)
            let range = CMTimeRange(start:.zero,duration:CMTime(seconds:2,preferredTimescale:600))
            try await mix.insertTimeRange(range,of:media,at:.zero)
            let track = mix.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid)!
            try track.insertTimeRange(range,of:try await tone.loadTracks(withMediaType:.audio)[0],at:.zero)
            let soundClip = try Clips.destination()
            let encoder = AVAssetExportSession(asset:mix,presetName:AVAssetExportPresetPassthrough)!
            if #available(iOS 18, *) { try await encoder.export(to:soundClip,as:.mov) }
            else {
                encoder.outputURL = soundClip
                encoder.outputFileType = .mov
                await encoder.export()
            }
            var options = Options()
            guard options.face == .off, Face.allCases == [.off, .bubble, .split] else {
                throw Failure("Front camera defaults")
            }
            var saved = Options()
            saved.clock = true
            saved.ink.style = .brackets
            let data = try JSONEncoder().encode(saved)
            var legacy = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            for (stored, expected) in [("Hidden", Face.off), ("Off", .off), ("Bubble", .bubble), ("Split", .split)] {
                legacy["face"] = stored
                let restored = try JSONDecoder().decode(Options.self, from: JSONSerialization.data(withJSONObject: legacy))
                var expectedSettings = saved
                expectedSettings.face = expected
                guard restored == expectedSettings else { throw Failure("Front camera migration: " + stored) }
            }
            legacy["face"] = "Hidden"
            legacy["look"] = "Thermal"
            legacy["compass"] = true
            legacy["corner"] = "Bottom left"
            let migrated = try JSONDecoder().decode(Options.self, from: JSONSerialization.data(withJSONObject: legacy))
            guard migrated == saved else { throw Failure("Settings migration") }
            for look in Look.allCases {
                saved.look = look
                let restored = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(saved))
                guard restored == saved else { throw Failure("Filter persistence") }
            }
            model.info = Take(dual:true)
            model.clip = source
            model.state = .edit
            if quick { return }
            var passed = [String]()
            let cases: [(Layout, Int)] = [(.stats, 0), (.clean, 0), (.bubble, 0), (.reaction, 0),
                (.original, 1), (.original, -1), (.reaction, 1), (.reaction, -1), (.bubble, 1), (.bubble, -1)]
            for (mode, turn) in cases {
                options.decoration = mode != .clean
                let take = Take(dual: true, turn: turn)
                let cut = Cut(start:0.25,end:1.25,from:0.5,to:0.75,speed: mode == .stats ? 0.5 : 1)
                let plan = Plan(take:take,options:options,layout:mode,cut:cut,original:mode == .original)
                let out = try await plan.export(soundClip)
                let asset = AVURLAsset(url:out)
                let length = try await asset.load(.duration).seconds
                guard let audio = try await asset.loadTracks(withMediaType:.audio).first,
                      abs((try await audio.load(.timeRange)).duration.seconds - cut.duration) < 0.10 else {
                    throw Failure("Audio duration mismatch in " + mode.rawValue)
                }
                let (cg,_) = try await AVAssetImageGenerator(asset:asset).image(at:.zero)
                let image = CIImage(cgImage:cg)
                func rgb(_ x: CGFloat,_ y: CGFloat) -> [UInt8] {
                    var bytes = [UInt8](repeating:0,count:4)
                    context.render(image,toBitmap:&bytes,rowBytes:4,bounds:CGRect(x:x,y:y,width:1,height:1),format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())
                    return bytes
                }
                guard abs(length-cut.duration)<0.08, image.extent.size == plan.size else { throw Failure("Size or duration \(mode) \(length)") }
                if mode == .reaction && (rgb(540,480)[0]<180 || rgb(540,1333)[2]<120 || rgb(570,1333)[0]<155) { throw Failure("Split \(rgb(540,480)) \(rgb(570,1333))") }
                if mode == .bubble && rgb(909,1749)[0]<200 { throw Failure("Bubble") }
                if mode == .original && rgb(960,540)[0]>60 { throw Failure("Original") }
                if mode == .clean && rgb(570,960)[0]>60 { throw Failure("Clean") }
                if turn != 0 {
                    func upright(_ x: CGFloat, _ y: CGFloat, height: CGFloat) -> Bool {
                        let delta = CGFloat(turn) * 140 * height / 720
                        return rgb(x, y + delta)[1] > 200 && rgb(x, y - delta)[1] < 180
                    }
                    if mode == .reaction && (!upright(540, plan.upper.midY, height: plan.upper.height)
                        || !upright(540, plan.lower.midY, height: plan.lower.height)) {
                        throw Failure("Reaction orientation \(turn)")
                    }
                    if mode == .bubble && (!upright(909, 1749, height: 270) || !upright(540, 960, height: 1920)) {
                        throw Failure("Bubble orientation \(turn)")
                    }
                    if mode == .original && !upright(960, 540, height: 1080) {
                        throw Failure("Original orientation \(turn)")
                    }
                }
                passed.append("\(mode.rawValue)@\(turn)")
                try passed.joined(separator:", ").write(to:report.appendingPathExtension("progress"),atomically:true,encoding:.utf8)
            }
            try "PASS \(passed) and audio timing, lift, settings migration, filters, trim, speed, dimensions".write(to:report,atomically:true,encoding:.utf8)
        } catch {
            model.problem = error.localizedDescription
            model.state = .unavailable
            try? "FAIL \(error)".write(to:report,atomically:true,encoding:.utf8)
        }
    }
}
#endif
