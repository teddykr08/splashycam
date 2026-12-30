#if DEBUG && targetEnvironment(simulator)
import AVFoundation
import UIKit

@MainActor enum ReleaseChecks {
    static let report = FileManager.default.temporaryDirectory.appendingPathComponent("check.txt")
    static let date = Date(timeIntervalSince1970: 1_800_000_000)

    static func result(_ message: String) {
        try? message.write(to: report, atomically: true, encoding: .utf8)
    }

    static func settings(seed: Bool, advanced: Bool, model: CameraModel) throws {
        var o = Options()
        o.face = .split
        o.look = .cam
        o.raise = true
        o.volume = false
        o.zoom = false
        o.timer = false
        o.decoration = false
        o.showTimestamp = false
        o.hiddenHUD = [.filter, .orientation, .corners, .speed, .rec]
        o.endOnMe = true
        o.saveCleanCopy = true
        o.askForTarget = true
        o.filmMeToo = true
        o.scopeLayout = .split
        o.sightEnabled = false
        o.leftHanded = true
        o.setAim(Sight(x: 0.01, y: 0.02), for: "main.1")
        o.setAim(Sight(x: 0.05, y: 0.03), for: "main.1")
        o.ink = Ink(style: .brackets, rgb: 0x123456, size: 16, thickness: 3,
                    gap: 8, opacity: 75, dot: true, outline: false)
        let defaults = UserDefaults.standard
        let rules = HostRules("243H")!
        if seed {
            defaults.set(advanced, forKey: Options.advancedKey)
            defaults.set(Face.split.rawValue, forKey: "lastFrontLayout")
            defaults.set(true, forKey: "SplashyCam.setupComplete")
            defaults.set(true, forKey: "SplashyCam.hostWelcomeSeen")
            model.updateTarget("Blue Team")
            model.agreement = HostAgreement(rules, before: Options())
            o.persist()
        } else {
            guard Options.load() == o, model.targetName == "Blue Team", model.host == rules,
                  defaults.object(forKey: Options.advancedKey) as? Bool == advanced,
                  defaults.string(forKey: "lastFrontLayout") == Face.split.rawValue,
                  defaults.bool(forKey: "SplashyCam.setupComplete"),
                  defaults.bool(forKey: "SplashyCam.hostWelcomeSeen")
            else { throw Failure("Settings changed on relaunch") }
        }
        result("PASS settings")
    }

    static func export(_ plan: Plan, url: URL, advanced: Bool) async throws {
        guard advanced == CommandLine.arguments.contains("-expectAdvanced"),
              plan.layout.usesStats, plan.options.timer, plan.options.showTimestamp,
              plan.options.shows(.rec), plan.options.zoom, !plan.scoped || plan.options.decoration
        else { throw Failure("Incorrect mode or missing HUD") }
        let output = try await plan.export(url)
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for n in [0, 30] {
            let image = try await generator.image(at: CMTime(value: Int64(n), timescale: 30)).image
            let path = report.deletingLastPathComponent().appendingPathComponent("frame-\(n).png")
            try UIImage(cgImage: image).pngData()!.write(to: path)
        }
        result("PASS exported frames")
    }

    static func recovery(_ model: CameraModel) async throws {
        guard let item = model.recent.first, item.take.interrupted == true,
              item.take.scope?.changes.last?.factor == 2, item.take.frontEnd != nil,
              !FileManager.default.fileExists(atPath: Ending.url(for: item.url).path)
        else { throw Failure("Lost interrupted recording or metadata") }
        let old = try? item.delivery.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if CommandLine.arguments.contains("-retry") && old == nil { throw Failure("Missing receipt") }
        for _ in 0..<100 where !model.sceneReady { try await Task.sleep(for: .milliseconds(50)) }
        model.resumeDeliveries()
        guard model.recovered?.id == item.id else { throw Failure("Missing recovery prompt") }
        for _ in 0..<1200 {
            if model.deliveryMessages[item.url] != nil && !model.delivering.contains(item.url) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let new = try item.delivery.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        guard item.status == "saved", old == nil || old == new else { throw Failure("Duplicate or missing import") }
        result("PASS interruption")
    }
}
#endif
