#if DEBUG && targetEnvironment(simulator)
import AVFoundation
import CoreImage
import UIKit

enum Smoke {
    @MainActor private static func checkCameraTransitions() throws {
        let camera = CameraModel()
        camera.state = .idle
        camera.setSceneReady(true)
        guard camera.enabled else { throw Failure("Shutter disabled while ready") }
        camera.setSceneReady(false)
        guard !camera.enabled else { throw Failure("Inactive scene armed") }
        camera.setSceneReady(true)
        camera.remainingSeconds = 3
        guard camera.storageBlocked, !camera.enabled else { throw Failure("Storage gate") }
        camera.remainingSeconds = 5
        guard !camera.storageBlocked, camera.enabled else { throw Failure("Storage recovery") }
        camera.state = .starting
        guard camera.enabled else { throw Failure("Stop unavailable during startup") }
        camera.state = .finishing
        guard !camera.enabled else { throw Failure("Shutter active during finish") }

        for withFrame in [false, true] {
            try checkEarlyStop(withFrame: withFrame)
        }
    }

    private static func checkEarlyStop(withFrame: Bool) throws {
        let empty = try Movie(width: 720, take: Take())
        if withFrame {
            let frame = CIImage(color: .black).cropped(to: empty.bounds)
            guard empty.append(frame, face: nil, time: .zero, context: CIContext()) != nil
            else { throw Failure("First frame fixture") }
        }
        var cancelled = false
        empty.finish { result in
            if case .failure(is Movie.EmptyTake) = result { cancelled = true }
        }
        guard cancelled, !FileManager.default.fileExists(atPath: empty.url.deletingLastPathComponent().path)
        else { throw Failure("Empty take cleanup") }
    }

    static func checkHostRules() throws {
        for scope in [true, false] {
            var defaults = Options()
            defaults.sightEnabled = scope
            guard !defaults.ruleEnabled(.both), defaults.recordingAppearance(host: nil).decoration == scope
            else { throw Failure("Fresh capture preferences") }
            var all = HostRules()
            for rule in ClipRule.allCases { all[rule] = true }
            defaults.showTimestamp = false
            defaults.decoration = false
            all.apply(to: &defaults)
            defaults.frontLayout = .split
            let appearance = defaults.recordingAppearance(host: all)
            var take = Take(dual: true, appearance: appearance)
            if scope { take.scope = ScopeRecording(sight: Sight(x: 0, y: 0), field: 90, zoom: 1) }
            guard take.initialLayout == .reaction, appearance.showTimestamp, appearance.decoration,
                  appearance.askForTarget == true, appearance.saveCleanCopy, defaults.endOnMe
            else { throw Failure("Host quick save defaults") }
            var edit = appearance
            edit.frontLayout = .bubble
            edit.showTimestamp = false
            guard take.initialLayout == .reaction, defaults.showTimestamp, defaults.frontLayout == .split
            else { throw Failure("Edits leaked into defaults") }
        }
        let scope = ScopeRecording(sight: Sight(x: 0, y: 0), field: 90, zoom: 1)
        guard !Take(scope: scope, fillOverride: true).initialFull,
              !Take(scope: scope).initialFull, !Take(turn: 1).initialFull else { throw Failure("Full migration") }
        for layout in HostRules.layouts {
            for look in HostRules.filters {
                for wide in HostRules.flags {
                    for full in HostRules.flags {
                        var draft = HostRules()
                        draft.layout = layout
                        draft.filter = look
                        draft.wide = wide
                        draft.full = full
                        draft.choose(.both, false)
                        draft.choose(.date, true)
                        draft.choose(.target, false)
                        guard let rules = HostRules(draft.code.lowercased()), rules == draft,
                              rules.code.count == 6 else { throw Failure("Host format round trip") }
                        var player = Options()
                        player.look = .night
                        player.saveCleanCopy = true
                        let agreement = HostAgreement(rules, before: player)
                        rules.apply(to: &player)
                        let appearance = player.recordingAppearance(host: rules)
                        let take = Take(scope: scope, appearance: appearance)
                        let saved = try JSONDecoder().decode(Take.self, from: JSONEncoder().encode(take))
                        let expected = layout == .bubble || layout == .reaction ? Layout.clean : layout ?? .stats
                        guard !rules.differs(from: player), saved.initialLayout == expected,
                              saved.initialFull == (full ?? false), saved.appearance?.exportWide == wide,
                              saved.appearance?.look == (look ?? .night), appearance.saveCleanCopy,
                              player.recordingTarget("Blue", host: rules) == nil,
                              Take(dual: true, appearance: appearance).initialLayout == (layout ?? .bubble)
                        else { throw Failure("Host format defaults") }
                        agreement.remove(from: &player)
                        guard player.exportLayout == nil, player.exportWide == nil, player.exportFull == nil,
                              player.look == .night, player.saveCleanCopy else { throw Failure("Host format removal") }
                    }
                }
            }
        }
        var restored = Options()
        restored.saveCleanCopy = true
        restored.endOnMe = true
        guard let oldOff = HostRules("SC1-000") else { throw Failure("Legacy flags") }
        let previous = HostAgreement(oldOff, before: restored)
        oldOff.apply(to: &restored)
        previous.remove(from: &restored)
        guard restored.showTimestamp, restored.saveCleanCopy, !restored.endOnMe else {
            throw Failure("Legacy removal")
        }
        var codes = Set<String>()
        for mask in 1...63 {
            var draft = HostRules()
            for rule in ClipRule.allCases { draft[rule] = mask & rule.bit != 0 }
            let code = draft.code
            guard codes.insert(code).inserted, HostRules(code.lowercased()) == draft,
                  code.count == 4, !code.contains(where: { "O0I1L".contains($0) }) else {
                throw Failure("Host code round trip")
            }
            for i in code.indices {
                for char in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" where char != code[i] {
                    var typo = code
                    typo.replaceSubrange(i...i, with: [char])
                    guard HostRules(typo) == nil else { throw Failure("Host code typo accepted") }
                }
            }
            var player = Options()
            player.look = .night
            player.ink.style = .brackets
            player.raise = true
            player.zoom = false
            player.decoration = false
            player.showTimestamp = false
            player.setAim(Sight(x: 0.03, y: 0.02), for: "main.0")
            let before = player
            let saved = HostAgreement(draft, before: player)
            draft.apply(to: &player)
            guard !draft.differs(from: player), player.endOnMe == draft[.ending],
                  player.saveCleanCopy == draft[.clean], player.showTimestamp == draft[.date],
                  player.decoration == draft[.crosshair], player.ruleEnabled(.both) == draft[.both],
                  player.ruleEnabled(.target) == draft[.target], !player.clipAppearance.endOnMe,
                  player.look == before.look, player.ink == before.ink, player.zoom == before.zoom,
                  player.raise == before.raise, player.sights == before.sights else {
                throw Failure("Host settings isolation")
            }
            let stored = try JSONDecoder().decode(HostAgreement.self, from: JSONEncoder().encode(saved))
            for rule in draft.requested {
                player.setRule(rule, false)
                guard stored.original.differs(from: player) else { throw Failure("Host change detection") }
                stored.original.apply(to: &player)
                guard !stored.original.differs(from: player) else { throw Failure("Host reset") }
            }
            stored.remove(from: &player)
            guard !player.endOnMe, !player.ruleEnabled(.both) else { throw Failure("Host removal") }
        }
        for scope in [true, false] {
            for face in Face.allCases {
                for film in [true, false] {
                    var player = Options()
                    player.sightEnabled = scope
                    player.face = face
                    player.filmMeToo = film
                    var rules = HostRules()
                    rules[.both] = true
                    let agreement = HostAgreement(rules, before: player)
                    rules.apply(to: &player)
                    guard player.face == (face == .off ? .bubble : face),
                          player.filmMeToo == true, !player.raise, !player.endOnMe else {
                        throw Failure("Dual consent isolation")
                    }
                    var split = player
                    split.sightEnabled = false
                    split.face = .split
                    split.sightEnabled = !scope
                    let restored = try JSONDecoder().decode(HostAgreement.self, from: JSONEncoder().encode(agreement))
                    restored.remove(from: &split)
                    guard split.face == (face == .off ? .off : .split),
                          (split.filmMeToo == true) == film else {
                        throw Failure("Host removal after changing Handheld layout")
                    }
                    player.sightEnabled = !scope
                    if player.scope { player.filmMeToo = false } else { player.face = .off }
                    agreement.remove(from: &player)
                    guard player.face == (player.scope ? face : .off),
                          (player.filmMeToo == true) == (player.scope ? false : film) else {
                        throw Failure("Host removal across camera modes")
                    }
                }
            }
        }
        guard let old = HostRules("SC1-011:Blue Team"), old[.target], old[.ending], !old[.date],
              HostRules("SC1-012") == nil, HostRules("SC1-111:") == nil else { throw Failure("Legacy codes") }
    }

    @MainActor private static func checkHostReplacement() throws {
        let defaults = UserDefaults.standard
        let savedOptions = defaults.data(forKey: Options.key)
        let savedAgreement = HostAgreement.load()
        defer {
            defaults.set(savedOptions, forKey: Options.key)
            HostAgreement.store(savedAgreement)
        }
        var both = HostRules()
        both[.both] = true
        both[.ending] = true
        var dateOnly = HostRules()
        dateOnly[.date] = true
        for optOut in [true, false] {
            HostAgreement.store(nil)
            var player = Options()
            let first = CameraModel()
            first.accept(both, options: &player)
            player = Options.load()
            guard player.filmMeToo == true, player.face == .bubble, player.endOnMe,
                  !player.raise else { throw Failure("Host camera acceptance") }
            player.sightEnabled = false
            player.face = .split
            if optOut {
                player.setRule(.both, false)
                player.endOnMe = false
            }
            player.sightEnabled = true
            player.persist()
            let relaunched = CameraModel()
            player = Options.load()
            guard relaunched.host == both, player.ruleEnabled(.both) == !optOut,
                  player.endOnMe == !optOut, (player.face != .off) == !optOut else {
                throw Failure("Host camera preferences after reload")
            }
            relaunched.accept(dateOnly, options: &player)
            let replacement = CameraModel()
            player = Options.load()
            guard replacement.host == dateOnly, player.face == .off,
                  player.filmMeToo != true, !player.endOnMe else { throw Failure("Host replacement") }
            replacement.removeHost(options: &player)
            player = Options.load()
            guard HostAgreement.load() == nil, player.face == .off,
                  player.filmMeToo != true, !player.endOnMe else { throw Failure("Host removal after replacement") }
        }
    }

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

    // Compare fine bars from the same chart, with zoom applied before
    // versus after reducing the sensor frame to 1080p.
    static func checkDetail(_ context: CIContext) throws -> String {
        let sensor = CGRect(x: 0, y: 0, width: 2160, height: 3840)
        let hd = CGRect(x: 0, y: 0, width: 1080, height: 1920)
        var pixels = Data()
        for x in 0..<2160 {
            let value: UInt8 = x % 4 < 2 ? 255 : 0
            pixels.append(contentsOf: [value, value, value, 255])
        }
        let chart = CIImage(bitmapData: pixels, bytesPerRow: pixels.count,
                            size: CGSize(width: 2160, height: 1), format: .RGBA8,
                            colorSpace: CGColorSpaceCreateDeviceRGB()).clampedToExtent().cropped(to: sensor)
        let one = CameraFrame.render(chart)
        let two = CameraFrame.render(chart, crop: SightCrop(size: sensor.size, field: 70, zoom: 2, sight: nil))
        // Materialize the HD input so Core Image cannot fuse its reduction
        // with the next zoom and read the original 4K pixels.
        guard let bitmap = context.createCGImage(one, from: hd, format: .RGBA8,
                                                 colorSpace: CGColorSpaceCreateDeviceRGB(), deferred: false)
        else { throw Failure("Missing HD test frame") }
        let old = CameraFrame.render(CIImage(cgImage: bitmap), crop: SightCrop(size: hd.size, field: 70, zoom: 2, sight: nil))
        guard one.extent == hd, two.extent == hd else { throw Failure("Incorrect HD bounds") }
        func contrast(_ image: CIImage) -> Int {
            var line = [UInt8](repeating: 0, count: 256)
            context.render(image, toBitmap: &line, rowBytes: 256,
                           bounds: CGRect(x: 508, y: 960, width: 64, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            let red = stride(from: 0, to: 256, by: 4).map { Int(line[$0]) }
            return red.max()! - red.min()!
        }
        // At 1× the new preview preserves the HD image. Compare against
        // rendering it through the previous 720p display path.
        let direct = CIImage(cgImage: bitmap)
        let small = direct.transformed(by: CGAffineTransform(scaleX: 2.0/3, y: 2.0/3))
        guard let proxy = context.createCGImage(small, from: CGRect(x: 0, y: 0, width: 720, height: 1280),
                                                format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB(), deferred: false)
        else { throw Failure("Missing 720p test frame") }
        let previous = CIImage(cgImage: proxy).transformed(by: CGAffineTransform(scaleX: 1.5, y: 1.5))
        let low = contrast(previous), full = contrast(direct)
        guard full > low else { throw Failure("Lost 1x detail") }
        let before = contrast(old), after = contrast(two)
        guard after > before, after > 180 else { throw Failure("Detail check failed \(before) to \(after)") }
        return "1x preview contrast \(low) to \(full), 2x chart contrast \(before) to \(after)"
    }

    private static func checkRecent(_ source: URL) async throws {
        let files = FileManager.default
        let store = RecentClips(root: URL.applicationSupportDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? files.removeItem(at: store.root) }
        try store.saveTarget("Blue Team")
        guard store.loadTarget() == "Blue Team" else { throw Failure("Target persistence") }
        var appearance = Options()
        appearance.look = .night
        appearance.face = .split
        appearance.decoration = false
        appearance.ink.rgb = 0x00FFFF
        appearance.sights = ["test": Sight(x: 1, y: 2)]
        let take = Take(dual: true, turn: -1, zoom: 2.5, targetName: store.loadTarget(),
                        appearance: appearance.clipAppearance)
        appearance.look = .none
        let legacy = try JSONDecoder().decode(Take.self, from: JSONEncoder().encode(Take(dual: true)))
        guard legacy.appearance == nil, legacy.initialLayout == .bubble,
              Take(dual: true, frontEnd: 0).initialLayout == .stats else { throw Failure("Legacy layout") }
        try store.saveTarget("")
        guard store.loadTarget().isEmpty else { throw Failure("Clear target") }
        let pending = try store.begin(take)
        try files.copyItem(at: source, to: pending)
        Clips.clear()
        guard try store.root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true,
              try store.list().isEmpty, files.fileExists(atPath: pending.path),
              files.fileExists(atPath: source.path) else { throw Failure("Original isolation") }
        try await store.recover()
        guard let item = try store.list().first, item.take.turn == -1, item.take.zoom == 2.5,
              item.take.dual, item.take.targetName == "Blue Team", files.contentsEqual(atPath: source.path, andPath: item.url.path),
              try store.list(now: item.expires.addingTimeInterval(-1)).count == 1,
              item.take.stopNotice?.contains("Recovered") == true, item.take.appearance?.look == .night, item.take.appearance?.decoration == false,
              item.take.appearance?.ink.rgb == 0x00FFFF, item.take.appearance?.sights == nil,
              item.take.initialLayout == .reaction,
              try store.list(now: item.expires, protecting: item.url).isEmpty,
              files.fileExists(atPath: item.url.path),
              try store.list(now: item.expires).isEmpty, !files.fileExists(atPath: item.url.path)
        else { throw Failure("Recovery, retention or metadata") }
        let next = try store.begin(take)
        try files.copyItem(at: source, to: next)
        _ = try store.commit(next)
        guard let saved = try store.list().first else { throw Failure("Missing original") }
        try store.delete(saved)
        try await store.recover()
        guard try store.list().isEmpty, !files.fileExists(atPath: saved.url.path) else { throw Failure("Permanent deletion") }
    }

    // Decode actual movie frames, independently of the compositor geometry.
    @MainActor static func checkBox() async throws {
        let context = CIContext()
        let samples = CommandLine.arguments.contains("-samples")
        for turn in [0, 1] {
            let scope = ScopeRecording(sight: Sight(x: 0, y: 0), field: 90, zoom: 1)
            let take = Take(turn: turn, targetName: "Blue Team", scope: scope)
            let movie = try Movie(width: 720, take: take)
            let chart = CIImage(cgImage: preview(front: false, turn: turn).image!)
                .transformed(by: CGAffineTransform(scaleX: 2, y: 2))
            let count = samples ? 90 : 6
            for n in 0...count {
                while !movie.video.isReadyForMoreMediaData {
                    if movie.writer.status == .failed { throw Failure("Chart writer failed") }
                    try await Task.sleep(for: .milliseconds(5))
                }
                let x = 360 + 220 * sin(Double(n) * .pi / 45)
                let dot = turn == 0 ? CGPoint(x: x, y: 430) : CGPoint(x: 150, y: 1000-x)
                let marker = CIImage(color: CIColor(red: 0, green: 1, blue: 1))
                    .cropped(to: CGRect(x: dot.x-12, y: dot.y-12, width: 24, height: 24))
                movie.append(marker.composited(over: chart), face: nil, time: CMTime(value: Int64(n), timescale: 30),
                             context: context)
            }
            let source: URL = try await withCheckedThrowingContinuation { c in movie.finish { c.resume(with: $0) } }
            for mounted in [true, false] {
                var info = take
                if !mounted { info.scope = nil }
                for wide in [false, true] {
                    for full in [false, true] {
                        let plan = Plan(take: info, options: Options(), layout: .stats,
                                        cut: Cut(end: 0.16), wideOverride: wide ? true : nil, full: full,
                                        handheldCrosshair: !mounted && turn != 0)
                        let output = try await plan.export(source)
                        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
                        let cg = try await generator.image(at: .zero).image
                        let frame = CIImage(cgImage: cg)
                        guard cg.width == (wide ? 1920 : 1080), cg.height == (wide ? 1080 : 1920)
                        else { throw Failure("Wrong output dimensions") }
                        func pixel(_ x: Int, _ y: Int) -> Int {
                            var bytes = [UInt8](repeating: 0, count: 4)
                            context.render(frame, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1),
                                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
                            return Int(bytes.prefix(3).max()!)
                        }
                        let boxed = !full && (mounted || turn != 0)
                        let cx = cg.width/2, cy = cg.height/2
                        if mounted && !full {
                            guard pixel(cx+26, cy) > 180, pixel(cx, cy+26) > 180 else {
                                throw Failure("Crosshair not centered")
                            }
                        } else if !mounted {
                            guard pixel(cx+26, cy) < 140 else { throw Failure("Unexpected handheld sight") }
                        }
                        let edge = boxed ? 360 : (wide == (turn != 0) ? 0 : 656)
                        for short in [12, 540, 1067] {
                            func sample(_ long: Int) -> Int { wide ? pixel(long, short) : pixel(short, long) }
                            guard sample(edge+2) > 36, sample(1917-edge) > 36 else { throw Failure("Picture inset") }
                            if edge > 0 {
                                guard sample(edge-3) < 16, sample(1922-edge) < 16,
                                      sample(40) < 16, sample(1879) < 16 else { throw Failure("Nonblack bars") }
                            }
                        }
                    }
                }
            }
            if samples {
                for wide in [false, true] {
                    let plan = Plan(take: take, options: Options(), layout: .stats, cut: Cut(end: 3), wideOverride: wide)
                    let output = try await plan.export(source)
                    let name = "sample-\(turn)-\(wide).mov"
                    let file = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                    try? FileManager.default.removeItem(at: file)
                    try FileManager.default.copyItem(at: output, to: file)
                }
            }
        }
    }

    // A displaced target must survive both rotations, the middle box,
    // changes of zoom and an uncropped export from the same recording.
    @MainActor static func checkScope(_ model: CameraModel) async throws {
        let context = CIContext()
        let angle = Sight(x: atan2(30, 640), y: atan2(100, 640))
        let scope = ScopeRecording(sight: angle, field: 90, zoom: 1)
        let dual = CommandLine.arguments.contains("-checkPair")
        let movie = try Movie(width: 720, take: Take(dual: dual, scope: scope))
        let face = CIImage(color: .red).cropped(to: movie.bounds)
        let target = CGRect(x: 370, y: 520, width: 40, height: 40)
        let frame = CIImage(color: .green).cropped(to: target)
            .composited(over: CIImage(color: .blue).cropped(to: movie.bounds))
        for i in 0...18 {
            while !movie.video.isReadyForMoreMediaData {
                if movie.writer.status == .failed { throw Failure("Scope writer failed") }
                try await Task.sleep(for: .milliseconds(5))
            }
            movie.append(frame, face: dual && i < 10 ? face : nil, time: CMTime(value: Int64(i), timescale: 30),
                         context: context, zoom: i < 9 ? 1 : 2)
        }
        let url: URL = try await withCheckedThrowingContinuation { c in movie.finish { c.resume(with: $0) } }
        guard var take = try RecentClips.shared.list().first(where: { $0.url == url })?.take,
              take.scope?.changes.last?.factor == 2 else { throw Failure("Missing zoom history") }
        if dual {
            guard take.dual, let end = take.frontEnd, abs(end - 10.0/30) < 0.001 else {
                throw Failure("Missing front cutoff")
            }
            var settings = Options()
            guard settings.filmMeToo != true else { throw Failure("Scope front default") }
            settings.filmMeToo = true
            let restored = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(settings))
            guard restored.filmMeToo == true, restored.face == .off else { throw Failure("Scope front preference") }
        }
        var options = Options()
        options.showTimestamp = false
        options.decoration = false
        func check(_ image: CIImage, _ point: CGPoint) throws {
            var bytes = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(origin: point, size: CGSize(width: 1, height: 1)),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            if bytes[1] < 180 || bytes[2] > 90 { throw Failure("Miss at \(point) · \(bytes)") }
        }
        for turn in [0, 1, -1] {
            take.turn = turn
            for t in [0.0, 0.4] {
                let available = scope.crop(size: movie.bounds.size, turn: turn, seconds: t)
                    .available(from: movie.bounds)
                let view = turn == 0 ? CGSize(width: 390, height: 844) : CGSize(width: 844, height: 390)
                let window = ScopeGuide.Preview(available: available, view: view, sideways: turn != 0,
                                                panel: ScopeGuide.box(wide: false).size).window
                let preview = CameraFrame.scopePreview(frame, window: window).oriented(take.videoOrientation)
                try check(preview, CGPoint(x: preview.extent.midX, y: preview.extent.midY))
            }
            if dual {
                for layout in [Layout.bubble, .reaction, .stats] {
                    let plan = Plan(take: take, options: options, layout: layout, cut: Cut(end: 0.5),
                                    wideOverride: turn == -1)
                    let output = try await plan.export(url)
                    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
                    generator.requestedTimeToleranceBefore = .zero
                    generator.requestedTimeToleranceAfter = .zero
                    for t in [0.1, 0.4] {
                        let (cg, _) = try await generator.image(at: CMTime(seconds: t, preferredTimescale: 30))
                        let image = CIImage(cgImage: cg)
                        let picture = plan.rearPanel
                        try check(image, CGPoint(x: picture.midX, y: picture.midY))
                        let rect = layout.split ? plan.lower : plan.bubbleRect
                        var pixel = [UInt8](repeating: 0, count: 4)
                        context.render(image, toBitmap: &pixel, rowBytes: 4,
                                       bounds: CGRect(x: rect.midX, y: rect.midY, width: 1, height: 1),
                                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
                        guard (pixel[0] > 180) == (layout != .stats && t < 0.3) else {
                            throw Failure("Front layout or cutoff failed at \(t) \(layout) \(turn) \(pixel)")
                        }
                    }
                }
            }
            if dual {
                let late = Plan(take: take, options: options, layout: .stats, cut: Cut(start: 0.4, end: 0.5))
                guard !late.hasFace else { throw Failure("Face available after front cutoff") }
            }
            // Verify the reticle against the recorded target after rotating and
            // resizing the uncropped rear feed. Test both output orientations.
            for wide in [false, true] {
                var marked = options
                marked.decoration = true
                marked.ink.dot = true
                marked.ink.rgb = 0xFF00FF
                let plan = Plan(take: take, options: marked, layout: .clean, cut: Cut(end: 0.3),
                                wideOverride: wide, full: true)
                let out = try await plan.export(url)
                let (cg, _) = try await AVAssetImageGenerator(asset: AVURLAsset(url: out)).image(at: .zero)
                let image = CIImage(cgImage: cg)
                let k: CGFloat = wide == (turn != 0) ? 1080 / 720.0 : 1080 / 1280.0
                let x = plan.size.width / 2 + (turn == 0 ? 30 : CGFloat(turn) * 100) * k
                let y = plan.size.height / 2 + (turn == 0 ? -100 : CGFloat(turn) * 30) * k
                var pixel = [UInt8](repeating: 0, count: 4)
                context.render(image, toBitmap: &pixel, rowBytes: 4,
                               bounds: CGRect(x: x, y: y, width: 1, height: 1),
                               format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
                guard pixel[0] > 160, pixel[2] > 160 else { throw Failure("Full crosshair \(turn) \(wide) \(pixel)") }
                try check(image, CGPoint(x: x + 8, y: y + 8))
            }
            for (full, wide) in [(false, false), (false, true), (true, turn != 0)] {
                let plan = Plan(take: take, options: options, layout: .clean, cut: Cut(end: 0.5),
                                wideOverride: wide, full: full)
                let output = try await plan.export(url)
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                for t in [0.0, 0.4] {
                    let (cg, _) = try await generator.image(at: CMTime(seconds: t, preferredTimescale: 30))
                    let point = full ? (turn == 0 ? CGPoint(x: 585, y: 810) :
                        CGPoint(x: 960 + 150 * turn, y: 540 + 45 * turn)) :
                        CGPoint(x: plan.size.width / 2, y: plan.size.height / 2)
                    try check(CIImage(cgImage: cg), point)
                }
            }
        }
        model.info = take
        model.clip = url
        model.state = .edit
    }

    private static func makeEnding(source: URL, face: CIImage, context: CIContext) async throws -> Ending {
        // A short, separate portrait stream models tapping stop early.
        let movie = try Movie(width: 720, take: Take(), temporary: true)
        for i in 0...16 {
            while !movie.video.isReadyForMoreMediaData {
                if movie.writer.status == .failed { throw Failure("Reaction writer failed") }
                try await Task.sleep(for: .milliseconds(5))
            }
            movie.append(face, face: nil, time: CMTime(value: Int64(i), timescale: 30), context: context)
        }
        let video: URL = try await withCheckedThrowingContinuation { c in movie.finish { c.resume(with: $0) } }
        let mix = AVMutableComposition()
        let range = Cut().range(0, 0.5)
        let pictureAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: source)
        defer { withExtendedLifetime((pictureAsset, audioAsset)) {} }
        let picture = try await pictureAsset.loadTracks(withMediaType: .video)[0]
        try mix.addMutableTrack(withMediaType: .video, preferredTrackID: 1)!.insertTimeRange(range, of: picture, at: .zero)
        let sound = try await audioAsset.loadTracks(withMediaType: .audio)[0]
        try mix.addMutableTrack(withMediaType: .audio, preferredTrackID: 2)!.insertTimeRange(range, of: sound, at: .zero)
        let encoder = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetPassthrough)!
        let url = Ending.url(for: source)
        if #available(iOS 18, *) { try await encoder.export(to: url, as: .mov) }
        else {
            encoder.outputURL = url
            encoder.outputFileType = .mov
            await encoder.export()
        }
        return try await Ending.load(url)
    }

    @MainActor static func checkEnding(source: URL, face: CIImage, context: CIContext, model: CameraModel) async throws {
        let ending = try await makeEnding(source: source, face: face, context: context)
        for mounted in [false, true] {
            for turn in [0, -1, 1] {
                var take = Take(dual: true, turn: turn)
                if mounted { take.scope = ScopeRecording(sight: Sight(x: 0, y: 0), field: 70, zoom: 1) }
                var plan = Plan(take: take, options: Options(), layout: .stats,
                                cut: Cut(start: 0.25, end: 0.75, from: 0.3, to: 0.55, speed: 0.5), ending: ending)
                let out = try await plan.export(source)
                let asset = AVURLAsset(url: out)
                let length = try await asset.load(.duration).seconds
                guard abs(length - 1.5833) < 0.06,
                      let audio = try await asset.loadTracks(withMediaType: .audio).first,
                      try await audio.load(.timeRange).end.seconds > 1.49 else { throw Failure("Ending length or audio") }
                let generator = AVAssetImageGenerator(asset: asset)
                generator.requestedTimeToleranceAfter = .zero
                generator.requestedTimeToleranceBefore = .zero
                func pixel(_ image: CIImage, _ x: CGFloat, _ y: CGFloat) -> [UInt8] {
                    var bytes = [UInt8](repeating: 0, count: 4)
                    context.render(image, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1),
                                   format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
                    return bytes
                }
                let box = plan.rearPanel
                let k = max(box.width / (turn == 0 ? 720 : 1280), box.height / (turn == 0 ? 1280 : 720))
                let (image, _) = try await generator.image(at: CMTime(value: 40, timescale: 30))
                let frame = CIImage(cgImage: image)
                let marker = pixel(frame, box.midX + (turn == 0 ? 140*k : 0), box.midY + CGFloat(turn)*140*k)
                let skin = pixel(frame, box.midX + 30, box.midY)
                guard marker[1] > 190, marker[0] < 70, skin[0] > 190, skin[2] < 100 else {
                    throw Failure("Ending rotation or crosshair \(turn) \(mounted) \(marker) \(skin)")
                }
                func hasLettering(x: CGFloat, y: CGFloat) -> Bool {
                    let rect = CGRect(x: x, y: y, width: 320, height: 56)
                    var bytes = [UInt8](repeating: 0, count: 320 * 56 * 4)
                    context.render(frame, toBitmap: &bytes, rowBytes: 1280, bounds: rect,
                                   format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
                    return stride(from: 0, to: bytes.count, by: 4).contains {
                        bytes[$0] > 180 && bytes[$0 + 1] > 180 && bytes[$0 + 2] > 160
                    }
                }
                guard hasLettering(x: 100, y: plan.bandHUD ? 1600 : 90),
                      hasLettering(x: plan.size.width - 460, y: plan.bandHUD ? 274 : 90) else {
                    throw Failure("Missing date or branding on reaction")
                }
                var colors = Set<[UInt8]>()
                for n in [24, 27, 30] {
                    let (splash, _) = try await generator.image(at: CMTime(value: Int64(n), timescale: 30))
                    let color = pixel(CIImage(cgImage: splash), plan.size.width/2 + 380, plan.size.height/2)
                    guard color[2] > 40 else { throw Failure("Blank transition") }
                    colors.insert(color)
                }
                guard colors.count > 1 else { throw Failure("Still transition") }
                plan.ending = nil
                let (main, _) = try await plan.make(source)
                guard abs(main.duration.seconds - 0.75) < 0.01 else { throw Failure("Remove ending") }
                model.info = take
            }
        }
        model.clip = source
        model.state = .edit
    }

    @MainActor static func run(_ model: CameraModel) async {
        let report = FileManager.default.temporaryDirectory.appendingPathComponent("check.txt")
        do {
            try "Running".write(to: report, atomically: true, encoding: .utf8)
            let hd = RecordingBudget(bytes: 2_000_000_000, width: 1080, dual: false, cleanCopy: false, elapsed: 0)
            let pair = RecordingBudget(bytes: 2_000_000_000, width: 1080, dual: true, cleanCopy: false, elapsed: 0)
            let uhd = RecordingBudget(bytes: 2_000_000_000, width: 2160, dual: false, cleanCopy: true, elapsed: 0)
            let full = RecordingBudget(bytes: 300_000_000, width: 2160, dual: false, cleanCopy: true, elapsed: 20)
            guard hd.seconds > pair.seconds, pair.seconds > uhd.seconds, uhd.low,
                  !hd.low, full.low, full.seconds == 0 else { throw Failure("Storage budget") }
            var profiles = Options()
            let first = Sight(x: 0.02, y: 0.01)
            let second = Sight(x: 0.03, y: 0.04)
            profiles.setAim(first, for: "main.0")
            profiles.setAim(second, for: "ultra.1")
            profiles.setAim(second, for: "main.0")
            profiles = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(profiles))
            profiles.undoAim(for: "main.0")
            guard profiles.sights?["main.0"] == first, profiles.sights?["ultra.1"] == second else {
                throw Failure("Aim profile isolation")
            }
            profiles.setAim(nil, for: "main.0")
            profiles.undoAim(for: "main.0")
            profiles.undoAim(for: "ultra.1")
            guard profiles.sights?["main.0"] == first, profiles.sights?["ultra.1"] == nil,
                  profiles.previousAims?.isEmpty == true else { throw Failure("Undo aim reset") }
            if CommandLine.arguments.contains("-checkBox") {
                try await checkBox()
                try "PASS middle box".write(to: report, atomically: true, encoding: .utf8)
                return
            }
            if CommandLine.arguments.contains("-checkScope") {
                try await checkScope(model)
                try "PASS scope".write(to: report, atomically: true, encoding: .utf8)
                return
            }
            var lift = Lift()
            for _ in 0..<10 { precondition(!lift.update(y: -1, recording: false)) }
            for _ in 0..<4 { precondition(!lift.update(y: -0.3, recording: false)) }
            for i in 0..<4 { precondition(lift.update(y: -1, recording: false) == (i == 3)) }
            for i in 0..<4 { precondition(lift.update(y: -0.2, recording: true) == (i == 3)) }
            let interrupt = CommandLine.arguments.contains("-interruptMovie")
            var testTake = Take(dual: true)
            let hostCapture = CommandLine.arguments.contains("-hostCapture")
            var defaults = Options.load()
            if CommandLine.arguments.contains("-checkHostSave") {
                var draft = HostRules()
                draft.wide = true
                draft.full = true
                draft.layout = .reaction
                draft.filter = .night
                draft.choose(.both, true)
                draft.choose(.crosshair, true)
                draft.choose(.date, false)
                guard let rules = HostRules(draft.code) else { throw Failure("Invalid host preset") }
                model.accept(rules, options: &defaults)
                testTake.appearance = Options.load().recordingAppearance(host: model.host)
                testTake.scope = ScopeRecording(sight: Sight(x: 0, y: 0), field: 90, zoom: 1)
            }
            if CommandLine.arguments.contains("-compare") {
                var fixture = Options()
                fixture.sightEnabled = CommandLine.arguments.contains("-scopeReview")
                fixture.face = .bubble
                testTake.date = ReleaseChecks.date
                testTake.appearance = fixture.recordingAppearance(host: nil)
                if fixture.scope { testTake.scope = ScopeRecording(sight: Sight(x: 0, y: 0), field: 90, zoom: 1) }
            }
            if hostCapture {
                // Use settings from the real host entry screen with synthetic camera inputs.
                guard let host = model.host, !host.differs(from: defaults),
                      ClipRule.allCases.allSatisfy({ host[$0] }) else {
                    throw Failure("Accept the all-options code before -hostCapture")
                }
                testTake.dual = defaults.ruleEnabled(.both)
                testTake.targetName = model.targetName
                testTake.appearance = defaults.recordingAppearance(host: host)
                if defaults.scope {
                    testTake.scope = ScopeRecording(sight: Sight(x: 0, y: 0), field: 90, zoom: 1)
                }
            }
            if interrupt {
                testTake.scope = ScopeRecording(sight: Sight(x: 0, y: 0), field: 90, zoom: 1)
            }
            let movie = try Movie(width: 720, take: testTake)
            let context = CIContext()
            let detail = try checkDetail(context)
            let quick = CommandLine.arguments.contains("-quick")
            // A green patch right of center in each portrait buffer must move
            // above/below both pane centers for opposite landscape rotations.
            func marked(_ image: CIImage) -> CIImage {
                guard !quick || CommandLine.arguments.contains("-checkEnding") else { return image }
                return CIImage(color: CIColor(red: 0, green: 1, blue: 0))
                    .cropped(to: CGRect(x: 476, y: 616, width: 48, height: 48))
                    .composited(over: image)
            }
            let face = marked(CIImage(color: CIColor(red: 1, green: 0.45, blue: 0.1)).cropped(to: movie.bounds))
            let fps: Int32 = CommandLine.arguments.contains("-sixty") ? 60 : 30
            let withSound = interrupt && CommandLine.arguments.contains("-withSound")
            let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
            let packet = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600)!
            packet.frameLength = 1600
            for n in 0..<1600 { packet.floatChannelData![0][n] = Float(0.05 * sin(Double(n)*0.05)) }
            for i in 0...Int(fps * (interrupt ? 8 : 2)) {
                while !movie.video.isReadyForMoreMediaData {
                    if movie.writer.status == .failed { throw Failure("Writer failed.") }
                    try await Task.sleep(for: .milliseconds(5))
                }
                let bg = CIImage(color: CIColor(red: 0.03, green: CGFloat(i) * 0.3 / CGFloat(fps), blue: 0.65)).cropped(to: movie.bounds)
                let frame = interrupt ? CIFilter(name: "CIRandomGenerator")!.outputImage!.cropped(to: movie.bounds) : marked(bg)
                movie.append(frame, face: interrupt && i >= 90 ? nil : face,
                             time: CMTime(value: Int64(i), timescale: fps), context: context,
                             zoom: interrupt && i >= 30 ? 2 : nil)
                if withSound {
                    var sample: CMSampleBuffer?
                    let status = CMAudioSampleBufferCreateWithPacketDescriptions(
                        allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil,
                        refcon: nil, formatDescription: format.formatDescription, sampleCount: 1600,
                        presentationTimeStamp: CMTime(value: Int64(i), timescale: fps),
                        packetDescriptions: nil, sampleBufferOut: &sample)
                    guard status == noErr, let sample,
                          CMSampleBufferSetDataBufferFromAudioBufferList(sample, blockBufferAllocator: nil,
                            blockBufferMemoryAllocator: nil, flags: 0, bufferList: packet.audioBufferList) == noErr,
                          CMSampleBufferSetDataReady(sample) == noErr else { throw Failure("Audio sample") }
                    while !movie.audio.isReadyForMoreMediaData {
                        if movie.writer.status == .failed { throw Failure("Audio writer") }
                        try await Task.sleep(for: .milliseconds(5))
                    }
                    guard movie.audio.append(sample) else { throw Failure("Audio append") }
                } else if interrupt && i == 0 { movie.audio.markAsFinished() }
            }
            if interrupt {
                try "READY".write(to: report, atomically: true, encoding: .utf8)
                // Let the simulator test terminate us before finishWriting.
                try await Task.sleep(for: .seconds(60))
                withExtendedLifetime(movie) {}
                return
            }
            let source: URL = try await withCheckedThrowingContinuation { c in movie.finish { c.resume(with: $0) } }
            if CommandLine.arguments.contains("-checkHostSave") {
                guard let recorded = try RecentClips.shared.list().first(where: { $0.url == source }) else {
                    throw Failure("Missing host clip")
                }
                model.action = .save
                model.info = recorded.take
                model.clip = source
                model.state = .review
                return
            }
            if CommandLine.arguments.contains("-compare") {
                model.info = testTake
                model.clip = source
                model.state = .review
                return
            }
            try await checkRecent(source)
            // Add a generated tone to exercise audio retiming without using a microphone.
            let audioURL = try Clips.destination().deletingPathExtension().appendingPathExtension("caf")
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
            if hostCapture {
                guard defaults.endOnMe, let recorded = try RecentClips.shared.list().first(where: { $0.url == source }),
                      recorded.take.appearance == testTake.appearance,
                      recorded.take.initialLayout == testTake.initialLayout else {
                    throw Failure("Host options lost during recording")
                }
                _ = try await makeEnding(source: soundClip, face: face, context: context)
                await model.preparePlaybackAudio()
                model.info = recorded.take
                model.clip = soundClip
                model.state = .review
                try "PASS host capture".write(to: report, atomically: true, encoding: .utf8)
                return
            }
            var options = Options()
            guard !options.endOnMe, !options.saveCleanCopy, options.scope, !options.raise, options.showTimestamp, options.timer, options.shows(.rec), options.filmMeToo != true, options.face == .off, Face.allCases == [.off, .bubble, .split] else {
                throw Failure("Front camera defaults")
            }
            try checkCameraTransitions()
            try checkHostRules()
            try checkHostReplacement()
            var saved = Options()
            saved.sightEnabled = false
            saved.endOnMe = true
            saved.raise = true
            saved.ink.style = .brackets
            let data = try JSONEncoder().encode(saved)
            var legacy = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            legacy["clock"] = false
            var upgraded = try JSONDecoder().decode(Options.self, from: JSONSerialization.data(withJSONObject: legacy))
            guard upgraded.showTimestamp, !upgraded.scope else { throw Failure("Live clock upgrade") }
            legacy["hideLiveClock"] = true
            upgraded = try JSONDecoder().decode(Options.self, from: JSONSerialization.data(withJSONObject: legacy))
            guard !upgraded.showTimestamp else { throw Failure("Previous live opt-out") }
            upgraded.showTimestamp = true
            guard upgraded == saved else { throw Failure("Re-enable unified timestamp") }
            legacy.removeValue(forKey: "hideLiveClock")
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
            saved.showTimestamp = false
            saved.hiddenHUD = [.rec, .filter]
            for look in Look.allCases {
                saved.look = look
                let restored = try JSONDecoder().decode(Options.self, from: JSONEncoder().encode(saved))
                guard restored == saved else { throw Failure("Filter persistence") }
            }
            let args = CommandLine.arguments
            if args.contains("-checkEnding") {
                try await checkEnding(source: soundClip, face: face, context: context, model: model)
                try "PASS endings".write(to: report, atomically: true, encoding: .utf8)
                return
            }
            if args.contains("-checkCrosshair") {
                var appearance = Options()
                appearance.ink.dot = true
                appearance.ink.rgb = 0xFF00FF
                for enabled in [false, true] {
                    let plan = Plan(take: Take(dual: true), options: appearance, layout: .bubble,
                                    cut: Cut(end: 0.3), handheldCrosshair: enabled)
                    let out = try await plan.export(soundClip)
                    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: out))
                    let frame = try await generator.image(at: .zero).image
                    var pixel = [UInt8](repeating: 0, count: 4)
                    context.render(CIImage(cgImage: frame), toBitmap: &pixel, rowBytes: 4,
                                   bounds: CGRect(x: 540, y: 960, width: 1, height: 1),
                                   format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
                    guard (pixel[0] > 150 && pixel[2] > 150) == enabled,
                          plan.options.showTimestamp else { throw Failure("Handheld crosshair") }
                }
                try "PASS crosshair".write(to: report, atomically: true, encoding: .utf8)
                return
            }
            if args.contains("-recentSave") { model.action = .save }
            model.info = Take(dual:true, turn: args.contains("-sideways") ? 1 : args.contains("-reverse") ? -1 : 0)
            if args.contains("-scopeReview") {
                model.info.scope = ScopeRecording(sight: Sight(x: 0, y: 0), field: 90, zoom: 1)
            }
            if args.contains("-target") { model.info.targetName = "Blue Team" }
            await model.preparePlaybackAudio()
            model.clip = source
            model.state = .edit
            if quick { try "PASS Recent clips".write(to: report, atomically: true, encoding: .utf8); return }
            var trial = Plan(take: Take(dual: true, turn: 1), options: Options(), layout: .stats,
                             cut: Cut(start: 0, end: 0.5, from: 0.1, to: 0.2, speed: 0.25))
            var writes = [URL]()
            let single = try await trial.saveCopies(soundClip) { writes.append($0) }
            guard writes == [single.file], !single.missingCleanCopy else { throw Failure("Extra copy opt-out") }
            writes.removeAll()
            trial.options.saveCleanCopy = true
            let partial = try await trial.saveCopies(soundClip) { file in
                writes.append(file)
                if writes.count == 2 { throw Failure("Simulated secondary save failure") }
            }
            guard writes.count == 2, partial.missingCleanCopy, partial.file == writes[0],
                  FileManager.default.fileExists(atPath: partial.file.path),
                  !FileManager.default.fileExists(atPath: writes[1].path),
                  trial.cut.speed(at: trial.recordedSeconds(at: 0.05)) == 1,
                  trial.cut.speed(at: trial.recordedSeconds(at: 0.3)) == 0.25,
                  trial.cut.speed(at: trial.recordedSeconds(at: 0.6)) == 1 else {
                throw Failure("Secondary save isolation or speed range")
            }
            try await trial.saveCleanCopy(soundClip) { writes.append($0) }
            guard writes.count == 3, writes[2] != partial.file,
                  writes[2].lastPathComponent.contains("Landscape"),
                  !FileManager.default.fileExists(atPath: writes[2].path),
                  FileManager.default.fileExists(atPath: partial.file.path) else {
                throw Failure("Clean-only retry")
            }
            trial.take.turn = 0
            writes.removeAll()
            let portrait = try await trial.saveCopies(soundClip) { file in
                writes.append(file)
                if writes.count == 2 {
                    let clean = AVURLAsset(url: file)
                    let length = try await clean.load(.duration)
                    let size = try await clean.loadTracks(withMediaType: .video).first?.load(.naturalSize)
                    guard abs(length.seconds - 0.5) < 0.05, size == CGSize(width: 1080, height: 1920) else {
                        throw Failure("Portrait clean copy duration or size")
                    }
                }
            }
            guard writes.count == 2, !portrait.missingCleanCopy else { throw Failure("Portrait clean copy") }
            var passed = [detail, "host codes, clean copies, secondary failure, clip appearance, expiry protection, speed range"]
            let cases: [(Layout, Int)] = [(.stats, 0), (.stats, 1), (.stats, -1), (.clean, 0), (.clean, 1), (.clean, -1), (.bubble, 0), (.reaction, 0),
                (.original, 1), (.original, -1), (.reaction, 1), (.reaction, -1), (.bubble, 1), (.bubble, -1)]
            for (index, entry) in (cases + [(.clean, 0), (.clean, 1), (.clean, -1)]).enumerated() {
                let (mode, turn) = entry
                let alternate = index >= cases.count
                options = Options()
                options.decoration = mode != .clean
                if mode == .stats {
                    if turn == -1 {
                        options.hiddenHUD = [.rec, .corners, .speed, .filter, .orientation]
                        options.zoom = false
                        options.timer = false
                        options.decoration = false
                    }
                }
                options.showTimestamp = turn != -1
                let take = Take(dual: true, turn: turn, targetName: turn == 1 ? "   " : "Blue Team")
                let cut = Cut(start:0.25,end:1.25,from:0.5,to:0.75,speed: mode == .stats ? 0.5 : 1)
                // Photos also exports an original from the active layout, including Split.
                let plan = Plan(take: take, options: options, layout: mode == .original ? .reaction : mode,
                                cut: cut, original: mode == .original, wideOverride: alternate ? turn == 0 : turn != 0, full: true)
                let out = try await plan.export(soundClip)
                let asset = AVURLAsset(url:out)
                let length = try await asset.load(.duration).seconds
                let track = try await asset.loadTracks(withMediaType: .video)[0]
                let renderedRate = try await track.load(.nominalFrameRate)
                guard abs(renderedRate - (cut.speed == 1 ? Float(fps) : 30)) < 1 else {
                    throw Failure("Unexpected frame rate \(renderedRate) in \(mode)")
                }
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
                let w = plan.size.width, h = plan.size.height
                guard (w > h) == (alternate ? turn == 0 : turn != 0) else { throw Failure("Wrong format") }
                // Check decoded video, including the extra landscape copy and Clean.
                func hasText(_ rect: CGRect) -> Bool {
                    let stride = Int(rect.width) * 4
                    var bytes = [UInt8](repeating: 0, count: stride * Int(rect.height))
                    context.render(image, toBitmap: &bytes, rowBytes: stride, bounds: rect,
                                   format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
                    return Swift.stride(from: 0, to: bytes.count, by: 4).contains {
                        bytes[$0] > 180 && bytes[$0 + 1] > 180 && bytes[$0 + 2] > 160
                    }
                }
                let inset: CGFloat = 90
                let targetY: CGFloat = plan.bandHUD ? plan.badgeRect.minY + 14 : mode.usesStats ? 184 : 32
                let targetX: CGFloat = plan.bandHUD ? plan.badgeRect.minX : mode.usesStats ? 90 : 32
                let clock = plan.bandHUD ? CGRect(x: plan.clockRect.minX, y: h-plan.clockRect.maxY, width: plan.clockRect.width, height: plan.clockRect.height)
                                         : CGRect(x: inset + 10, y: inset, width: 330, height: 56)
                guard hasText(clock) == (mode != .original && options.showTimestamp),
                      hasText(CGRect(x: targetX + 10, y: h - targetY - 56, width: 280, height: 56)) == (mode != .original && turn != 1)
                else { throw Failure("Date or target mismatch in \(mode) at \(turn)") }
                if mode.usesStats {
                    guard hasText(CGRect(x: w - 430, y: h - 170, width: 330, height: 80)) == options.timer,
                          hasText(CGRect(x: 80, y: 170, width: 920, height: 120)) == options.zoom,
                          (rgb(115, h - 131)[0] > 180) == options.shows(.rec) else {
                        throw Failure("Shared Stats missing in \(mode) at \(turn)")
                    }
                }
                if mode == .stats {
                    guard rgb(540, 480)[2] > 120,
                          (rgb(115, h - 131)[0] > 180) == options.shows(.rec),
                          hasText(CGRect(x: w - 430, y: h - 170, width: 330, height: 80)) == options.timer,
                          hasText(CGRect(x: 80, y: 170, width: 920, height: 120)) == options.zoom,
                          abs(plan.recordedSeconds(at: 0.5) - 0.625) < 0.001,
                          abs(plan.recordedSeconds(at: 1) - 1) < 0.001 else {
                        throw Failure("Stats HUD or timing mismatch at turn \(turn)")
                    }
                }
                let upper = plan.upper, lower = plan.lower
                if mode == .reaction && (rgb(lower.midX,lower.midY)[0] < 180 ||
                    rgb(upper.midX,upper.midY)[2] < 120 || rgb(upper.midX + 30,upper.midY)[0] > 60) {
                    throw Failure("Split")
                }
                if mode == .bubble && rgb(w-225,h-393)[0]<200 { throw Failure("Bubble") }
                if mode == .original && (rgb(960,540)[0] > 60 || rgb(1820, 80)[2] < 120 || rgb(900, 1000)[2] < 120) {
                    throw Failure("Original must fill the landscape canvas")
                }
                if mode.fullFramePreview && !alternate && (rgb(w/2,h-120)[2] < 120 || rgb(w/2,120)[2] < 120) {
                    throw Failure("Unexpected bars in \(mode) at turn \(turn)")
                }
                if mode == .clean && rgb(w/2+30,h/2)[0]>60 { throw Failure("Clean") }
                if mode == .clean {
                    let k = min(w / (turn == 0 ? 720 : 1280), h / (turn == 0 ? 1280 : 720))
                    let x = w / 2 + (turn == 0 ? 140 * k : 0), y = h / 2 + CGFloat(turn) * 140 * k
                    guard rgb(x, y)[1] > 200, rgb(x + 19*k,y)[1] > 200, rgb(x,y + 19*k)[1] > 200,
                          rgb(x + 30*k,y)[1] < 180, rgb(x,y + 30*k)[1] < 180 else {
                        throw Failure("Distorted marker at turn \(turn), wide \(plan.wide)")
                    }
                }
                if turn != 0 {
                    func upright(_ x: CGFloat, _ y: CGFloat, height: CGFloat) -> Bool {
                        let delta = CGFloat(turn) * 140 * height / 720
                        return rgb(x, y + delta)[1] > 200 && rgb(x, y - delta)[1] < 180
                    }
                    if mode == .reaction && (!upright(upper.midX, upper.midY, height: min(upper.height, upper.width * 9 / 16))
                        || !upright(lower.midX, lower.midY, height: lower.height)) {
                        throw Failure("Reaction orientation \(turn)")
                    }
                    if mode == .bubble && (!upright(w-225, h-393, height: 270) || !upright(w/2, h/2, height: h)) {
                        throw Failure("Bubble orientation \(turn)")
                    }
                    if mode == .original && !upright(960, 540, height: 1080) {
                        throw Failure("Original orientation \(turn)")
                    }
                }
                passed.append("\(mode.rawValue)@\(turn) \(Int(w))×\(Int(h)) \(Int(renderedRate.rounded()))fps")
                try passed.joined(separator:", ").write(to:report.appendingPathExtension("progress"),atomically:true,encoding:.utf8)
            }
            try "PASS \(passed) and dates, targets, Recent clips, audio timing, lift, settings migration, filters, trim, speed, dimensions".write(to:report,atomically:true,encoding:.utf8)
        } catch {
            model.problem = error.localizedDescription
            model.state = .unavailable
            try? "FAIL \(error)".write(to:report,atomically:true,encoding:.utf8)
        }
    }
}
#endif
