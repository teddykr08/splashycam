import AVFoundation
import UIKit

struct Ending {
    static let splash = CMTime(value: 10, timescale: 30)
    let asset: AVURLAsset
    let video: AVAssetTrack
    let audio: AVAssetTrack
    let range: CMTimeRange
    let sound: CMTimeRange

    static func url(for original: URL) -> URL {
        original.deletingLastPathComponent().appendingPathComponent("ending.mov")
    }

    static func load(_ url: URL) async throws -> Ending {
        let asset = AVURLAsset(url: url)
        guard try await asset.load(.isPlayable),
              let video = try await asset.loadTracks(withMediaType: .video).first,
              let audio = try await asset.loadTracks(withMediaType: .audio).first else {
            throw Failure("Missing reaction.")
        }
        let range = try await video.load(.timeRange)
        let sound = CMTimeRangeGetIntersection(range, otherRange: try await audio.load(.timeRange))
        guard range.duration.seconds > 0, sound.duration.seconds > 0 else { throw Failure("Empty reaction.") }
        return Ending(asset: asset, video: video, audio: audio, range: range, sound: sound)
    }

    func append(to edit: AVMutableComposition, at start: CMTime) throws {
        guard let picture = edit.addMutableTrack(withMediaType: .video, preferredTrackID: 3),
              let mic = edit.addMutableTrack(withMediaType: .audio, preferredTrackID: 4) else {
            throw Failure("Cannot add reaction.")
        }
        // Supply a time base for the generated splash without using up any reaction frames.
        let lead = CMTimeRange(start: range.start, duration: min(range.duration, Self.splash))
        try picture.insertTimeRange(lead, of: video, at: start)
        picture.scaleTimeRange(CMTimeRange(start: start, duration: lead.duration), toDuration: Self.splash)
        let faceStart = start + Self.splash
        try picture.insertTimeRange(range, of: video, at: faceStart)
        try mic.insertTimeRange(sound, of: audio, at: faceStart + (sound.start - range.start))
    }

    // A short burst of water with expanding scalloped rings and airborne drops.
    static func burst(size: CGSize, progress: CGFloat) -> CIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let c = renderer.cgContext
            UIColor(red: 0.02, green: 0.16, blue: 0.27, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            c.translateBy(x: size.width / 2, y: size.height / 2)
            let radius = hypot(size.width, size.height) * 0.6
            let colors: [UIColor] = [.white, .systemCyan, .systemBlue, UIColor(red: 0.02, green: 0.16, blue: 0.27, alpha: 1)]
            for (index, color) in colors.enumerated() {
                let t = max(0, progress * 1.5 + 0.09 - CGFloat(index) * 0.19)
                color.setFill()
                c.beginPath()
                for i in 0...180 {
                    let a = CGFloat(i) * .pi / 90
                    let r = radius * t * (1 + 0.09 * sin(9 * a + 5 * progress) + 0.055 * cos(17 * a))
                    let p = CGPoint(x: r * cos(a), y: r * sin(a))
                    if i == 0 { c.move(to: p) } else { c.addLine(to: p) }
                }
                c.closePath()
                c.fillPath()
                for i in 0..<17 {
                    let a = CGFloat(i) * 2.4
                    let r = radius * t * (1.22 + 0.14 * sin(a * 5))
                    let d = 12 + 16 * abs(cos(a))
                    c.fillEllipse(in: CGRect(x: r * cos(a), y: r * sin(a), width: d, height: d))
                }
            }
        }
        return CIImage(cgImage: image.cgImage!)
    }
}
