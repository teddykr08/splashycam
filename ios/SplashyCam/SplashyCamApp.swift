import SwiftUI
import AVKit

@main
struct SplashyCamApp: App {
    init() {
        Font.registerBrandFonts()
        Clips.clear()
    }
    var body: some Scene {
        WindowGroup { CameraScreen().preferredColorScheme(.light).tint(.navy) }
    }
}

struct Viewfinder: View {
    @ObservedObject var feed: PreviewFeed
    let turn: Int
    var body: some View {
        GeometryReader { proxy in
            if let frame = feed.image {
                let aspect = CGFloat(frame.width) / CGFloat(frame.height)
                Image(decorative: frame, scale: 1, orientation: turn == 0 ? .up : (turn > 0 ? .left : .right))
                    .resizable().aspectRatio(turn == 0 ? aspect : 1 / aspect, contentMode: .fill)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else {
                Color.black
            }
        }
        .allowsHitTesting(false)
    }
}

struct HardwareButtons: UIViewRepresentable {
    let enabled: Bool
    let action: () -> Void
    final class Host: UIView {
        var handler: (() -> Void)?
    }
    func makeUIView(context: Context) -> Host {
        let host = Host()
        host.backgroundColor = .clear
        if #available(iOS 17.2, *) {
            let interaction = AVCaptureEventInteraction { [weak host] event in
                if event.phase == .ended { host?.handler?() }
            }
            host.addInteraction(interaction)
        }
        return host
    }
    func updateUIView(_ host: Host, context: Context) {
        host.handler = action
        if #available(iOS 17.2, *) {
            for case let event as AVCaptureEventInteraction in host.interactions { event.isEnabled = enabled }
        }
    }
}

struct CameraChoice<Actions: View>: View {
    let title: String
    let message: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        ZStack {
            SplashBackdrop()
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 15) {
                        CameraMark(side: 80).accessibilityHidden(true)
                        BrandTitle(text: title, size: 30)
                        Text(message).font(.brandLabel)
                        actions()
                    }
                    .multilineTextAlignment(.center).foregroundStyle(Color.navy)
                    .padding(22).cardSurface().padding(24)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
            }
        }
    }
}

struct CameraScreen: View {
    @StateObject private var model = CameraModel()
    @State private var options = Options.load()
    @AppStorage(Options.advancedKey) private var advanced = false
    @AppStorage("reviewLook") private var reviewLook = Data()
    @AppStorage("SplashyCam.setupComplete") private var setupComplete = false
    @AppStorage("SplashyCam.hostWelcomeSeen") private var hostWelcomeSeen = false
    @State private var attaching = false
    @State private var fineTune = false
    private var needsSetup: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("-demo") || CommandLine.arguments.contains("-checkMovie") { return false }
        #endif
        return !setupComplete
    }

    private var reviewOptions: Options {
        var appearance = model.info.appearance ?? options
        // Reopened clips retain their capture look. Apply current choices
        // only for host rules that can still change at export time.
        if let host = model.host {
            for rule in [ClipRule.date, .target, .clean, .crosshair] where host.sets(rule) {
                appearance.setRule(rule, options.ruleEnabled(rule))
            }
        }
        return appearance
    }

    private func startCamera(mounted: Bool? = nil) {
        if let mounted { options.sightEnabled = mounted }
        model.checkAimOnOpen = mounted == true
        setupComplete = true
        restart()
    }

    @State private var demo = false
    @State private var demoRecording = false
    @State private var demoRear: PreviewFeed?
    @State private var demoFront: PreviewFeed?
    @State private var demoFace: Face?
    private var face: Face { demoFace ?? options.face }
    private var front: PreviewFeed? { model.frontPaused ? nil : model.camera?.frontFeed ?? demoFront }
    private var sideways: Bool { model.turn != 0 }
    @Environment(\.scenePhase) private var phase
    @State private var initialZoom: CGFloat?
    @State private var dragged = false
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if needsSetup && !hostWelcomeSeen {
                HostRulesScreen(options: $options, model: model, firstLaunch: true) {
                    hostWelcomeSeen = true
                }
            } else if needsSetup {
                CameraChoice(title: attaching ? "Attach your phone" : "How are you filming?",
                             message: attaching ? "Keep the rear lenses clear and facing forward. Scope detects the position and remembers your aim for each lens." : "Play water games away from traffic. Get permission to play there and to film everyone in the shot.") {
                    if attaching {
                        MountGuide()
                        Button("Check my aim") { startCamera(mounted: true) }.buttonStyle(SplashButton())
                        Button("Back") { attaching = false }.font(.brandLabel).frame(minHeight: 44)
                    } else {
                        Button { attaching = true } label: {
                            Label("Mounted on my water gun", systemImage: "scope").frame(maxWidth: .infinity)
                        }.buttonStyle(SplashButton())
                        Button { startCamera(mounted: false) } label: {
                            Label("Holding my phone", systemImage: "hand.raised.fill").frame(maxWidth: .infinity)
                        }.buttonStyle(SplashButton(fill: .sky))
                    }
                    Button("Skip for now") {
                        if attaching { options.sightEnabled = true }
                        startCamera()
                    }.font(.brandLabel).frame(minHeight: 44)
                }
                .task {
                    #if !targetEnvironment(simulator)
                    _ = await CameraModel.requestCaptureAccess()
                    #endif
                }
            } else if let url = model.clip, model.state == .review || model.state == .edit {
                Review(action: model.action, url: url, take: model.info, options: reviewOptions, model: model, endingMissing: model.endingMissing, done: {
                    model.clip = nil
                    model.refreshRecent()
                    Clips.clear()
                    if model.action != nil {
                        model.settings = true
                        model.showingRecent = true
                    }
                    restart()
                })
            } else if model.endingPending {
                CameraCanvas(turn: model.turn) { safe in
                    ZStack {
                        Color.navy
                        if let feed = model.endingFeed, let start = model.endingStart {
                            Viewfinder(feed: feed, turn: model.turn)
                            TimelineView(.periodic(from: start, by: 0.1)) { tick in
                                let count = max(1, 3 - Int(max(0, tick.date.timeIntervalSince(start))))
                                HStack(spacing: 12) {
                                    Circle().fill(.red).frame(width: 16, height: 16)
                                    Text("REC SELFIE").font(.system(size: 21, weight: .heavy))
                                    Text(String(count)).font(.system(size: 42, weight: .heavy)).monospacedDigit()
                                }
                                .lineLimit(1).minimumScaleFactor(0.75)
                                .foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 10)
                                .background(Color.navy, in: RoundedRectangle(cornerRadius: 20))
                                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.red, lineWidth: 3))
                                .padding(.horizontal, 10)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("Recording selfie with front camera and microphone")
                                .accessibilityValue("\(count) seconds remaining")
                                .frame(maxHeight: .infinity, alignment: .top).padding(.top, 16).padding(safe)
                            }
                        } else if model.savingEnding {
                            ProgressView("Saving clip…").tint(.white).foregroundStyle(.white)
                        } else {
                            VStack(spacing: 8) {
                                ProgressView("Preparing 3-second selfie…").tint(.white)
                                Text("Front camera + mic")
                            }.foregroundStyle(.white)
                        }
                        if !model.savingEnding {
                            Button(action: model.stopEnding) {
                                HStack {
                                    RoundedRectangle(cornerRadius: 5).fill(.red).frame(width: 23, height: 23)
                                    Text(model.endingStart == nil ? "Skip" : "Stop")
                                        .accessibilityLabel(model.endingStart == nil ? "Skip selfie" : "Stop selfie")
                                }
                            }.buttonStyle(SplashButton(fill: .cream))
                                .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 22).padding(safe)
                        }
                    }
                    .background(HardwareButtons(enabled: options.volume && !model.savingEnding, action: model.stopEnding))
                }
            } else {
                camera
            }
        }
        .statusBarHidden()
        .onChange(of: keepAwake, initial: true) { _, awake in
            UIApplication.shared.isIdleTimerDisabled = awake
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(isPresented: $model.showingRecent) { RecentList(model: model) }
        .task(id: model.recent.last?.expires) {
            guard let next = model.recent.last?.expires else { return }
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
            if !Task.isCancelled { model.refreshRecent() }
        }
        .task(id: storagePollInterval) {
            let interval = storagePollInterval
            guard interval > 0 else { return }
            model.refreshRecent()
            while !Task.isCancelled {
                model.checkStorage()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
        .task {
            let openOnLaunch = !needsSetup
            do {
                try await RecentClips.shared.recover()
                model.refreshRecent()
            } catch {
                model.refreshRecent()
                model.recentError = error.localizedDescription
            }
            #if DEBUG && targetEnvironment(simulator)
            let args = CommandLine.arguments
            if args.contains("-demo") {
                demo = true
                options = Options()
                if args.contains("-activeExtras") {
                    options.look = .night
                    options.filmMeToo = true
                    options.raise = true
                    options.endOnMe = true
                }
                if args.contains("-handheld") { options.sightEnabled = false }
                demoRecording = args.contains("-recording")
                if args.contains("-lowSpace") {
                    model.state = .idle
                    model.remainingSeconds = 3
                    model.lowStorage = true
                }
                if args.contains("-finishing") { model.state = .finishing }
                model.settings = args.contains("-mods") || args.contains("-editor")
                model.showingRecent = args.contains("-recent")
                if args.contains("-sideways") { model.turn = 1 }
                if args.contains("-leftHanded") { options.leftHanded = true }
                if args.contains("-reverse") { model.turn = -1 }
                if args.contains("-split") || args.contains("-bubble") {
                    demoFace = args.contains("-split") ? .split : .bubble
                    demoRear = Smoke.preview(front: false, turn: model.turn)
                    demoFront = Smoke.preview(front: true, turn: model.turn)
                }
                return
            }
            if args.contains("-checkMovie") {
                await Smoke.run(model)
                return
            }
            #endif
            if openOnLaunch { await model.open(options) }
        }
        .onChange(of: phase, initial: true) { _, value in
            model.setSceneReady(value == .active)
            if value == .background { model.background() }
            if value == .active && !model.active {
                model.active = true
                if !needsSetup && !model.settings && [.loading, .unavailable].contains(model.state) { restart() }
            }
        }
        .onChange(of: options) { previous, value in
            guard !demo else { return }
            Review.syncMods(from: previous, to: value)
            value.persist()
            if previous.sightEnabled != value.sightEnabled { model.refreshSight(value) }
            // Warm the selected preview while the drawer is still open.
            if value.look != previous.look {
                model.camera?.updatePreview(look: value.look)
            }
        }
    }

    private var keepAwake: Bool {
        phase == .active && !needsSetup && !model.settings && !model.showingRecent &&
            [.idle, .starting, .recording, .finishing].contains(model.state)
    }

    private var storagePollInterval: Int {
        // A synthetic preview has its own storage state until Recheck.
        phase == .active && !demo ? (recording ? 2 : 10) : 0
    }

    func restart() {
        guard !demo else { return }
        model.state = .loading
        Task { await model.open(options) }
    }

    private var scoped: Bool { options.scope && model.state != .unavailable }

    private func metric(_ name: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.system(size: 13, weight: .bold, design: .monospaced))
            Text(value).font(.headlineBrand(sideways ? 25 : 21))
        }
    }

    private var recLabel: some View {
        HStack(spacing: 6) {
            if recording {
                Circle().fill(Color.red).frame(width: 11, height: 11)
                    .accessibilityLabel("Recording")
                if options.shows(.rec) { Text("REC") }
                Image(systemName: "mic.fill").accessibilityLabel("Microphone recording")
            }
            if front != nil { Image(systemName: "2.circle").accessibilityLabel("Both cameras") }
        }.font(.system(size: 18, weight: .bold, design: .monospaced))
    }

    @ViewBuilder private var stripFace: some View {
        if !model.zeroing, let front {
            let diameter: CGFloat = sideways ? 60 : 32
            Viewfinder(feed: front, turn: model.turn)
                .frame(width: diameter, height: diameter).clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.cream, lineWidth: 2))
                .allowsHitTesting(false)
        } else if model.frontPaused {
            Image(systemName: "video.slash").accessibilityLabel("Front camera paused")
        }
    }

    private var readouts: some View {
        TimelineView(.periodic(from: .now, by: recording ? 0.1 : 1)) { tick in
            let elapsed = recording ? tick.date.timeIntervalSince(model.startTime) : 0
            let timer = Text(StatsTime.timer(elapsed))
                .font(.system(size: 18, weight: .bold, design: .monospaced))
            let clock = Text(StatsTime.stamp(tick.date))
                .font(.system(size: 14, weight: .bold, design: .monospaced))
            Group {
                if sideways {
                    VStack(spacing: 6) {
                        recLabel
                        if options.timer { timer }
                        stripFace
                        Spacer()
                        if options.zoom { metric("ZOOM", String(format: "%.2g×", (model.camera?.base ?? 1) * model.factor)) }
                        Spacer()
                        if options.shows(.filter) { metric("FILTER", options.look.rawValue) }
                        Spacer()
                        if options.clock { clock }
                    }.padding(.vertical, front == nil ? 36 : 10)
                } else {
                    HStack {
                        recLabel
                        Spacer()
                        stripFace
                        Spacer()
                        if options.timer { timer }
                    }.padding(.horizontal, 22)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Color.cream)
        }
    }

    private var portraitFooter: some View {
        HStack(spacing: 12) {
            if options.clock {
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    Text(StatsTime.stamp(tick.date))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                }
            }
            Spacer(minLength: 0)
            if options.zoom { metric("ZOOM", String(format: "%.2g×", (model.camera?.base ?? 1) * model.factor)) }
            Spacer(minLength: 0)
            if options.shows(.filter) { metric("FILTER", options.look.rawValue) }
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .foregroundStyle(Color.cream).padding(.horizontal, 22)
    }

    @ViewBuilder private var scopeGuide: some View {
        if scoped && sideways && !model.zeroing && (canEdit || recording) {
            let format = Review.scopeFraming(data: reviewLook, advanced: advanced,
                                            dual: recording && !demo ? model.info.dual : front != nil)
            let source = model.scopeWindow
            GeometryReader { geo in
                let size = geo.size
                // Both stages aspect-fill the same rotated sensor window.
                let bounds = CGRect(origin: .zero, size: size)
                let gate = ScopeGuide.rect(view: size, window: source, wide: format.wide, split: format.split)
                if !format.full && gate != bounds {
                    Path { path in
                        path.addRect(bounds)
                        path.addRect(gate)
                    }.fill(.black.opacity(0.29), style: FillStyle(eoFill: true))
                    Path(gate).stroke(Color.cream.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                }
                Text((format.full ? "Full · " : "") + (format.wide ? "16:9" : "9:16"))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.cream).padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color.navy.opacity(0.8), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 12)
            }.allowsHitTesting(false)
        }
    }

    private var scopeCorners: some View {
        Canvas { context, size in
            for x in [CGFloat(0), size.width] {
                for y in [CGFloat(0), size.height] {
                    var corner = Path()
                    corner.move(to: CGPoint(x: x, y: y + (y == 0 ? 16 : -16)))
                    corner.addLine(to: CGPoint(x: x, y: y))
                    corner.addLine(to: CGPoint(x: x + (x == 0 ? 16 : -16), y: y))
                    context.stroke(corner, with: .color(.cream), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
        }.padding(14).shadow(color: .navy, radius: 1).allowsHitTesting(false)
    }

    private var modsButton: some View {
        Button { model.settings = true } label: {
            Label("Mods", systemImage: "gearshape.fill").font(.headlineBrand(17))
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .foregroundStyle(Color.navy).padding(.horizontal, 14).frame(height: 48)
                .sticker(Capsule(), fill: .cream)
        }.disabled(!canEdit).opacity(canEdit ? 1 : 0.6)
    }

    private func panel(left: Bool, inset: CGFloat) -> some View {
        Group {
            if model.zeroing || left != (options.leftHanded == true) {
                readouts
            } else {
                VStack(spacing: 0) {
                    Group {
                        if options.zoom {
                            ViewThatFits(in: .horizontal) {
                                zoomPill.fixedSize()
                                zoomButtons(compact: true).fixedSize()
                            }
                        } else { Spacer() }
                    }.frame(maxHeight: .infinity)
                    if model.state == .finishing {
                        Color.clear.frame(height: 86)
                    } else { shutter }
                    modsButton.frame(maxHeight: .infinity)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(left ? .leading : .trailing, inset)
        .background(Color.navy)
        .clipped()
    }

    private var calibration: some View {
        GeometryReader { geo in
            let checking = model.draftSight != nil
            Color.clear.contentShape(Rectangle()).onTapGesture { point in
                model.calibrate(point, size: geo.size, options: options)
            }
            VStack {
                VStack(spacing: 3) {
                    Text("Check your aim").font(.headlineBrand(20))
                    Text(checking ? model.sightMessage : "Spray at something about 5 metres away. Tap where the water lands.")
                }
                    .multilineTextAlignment(.center).font(.brandLabel).padding(10)
                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 16))
                    .allowsHitTesting(false)
                Spacer()
                HStack(spacing: 6) {
                    if checking {
                        Button { model.undoAdjustment(options) } label: {
                            Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
                                .background(Color.navy, in: Circle())
                        }.accessibilityLabel("Undo adjustment")
                    }
                    if checking || fineTune {
                        ForEach(["left", "up", "down", "right"], id: \.self) { direction in
                            Button {
                                let dx: CGFloat = direction == "left" ? -2 : direction == "right" ? 2 : 0
                                let dy: CGFloat = direction == "up" ? -2 : direction == "down" ? 2 : 0
                                model.calibrate(CGPoint(x: geo.size.width/2 + dx, y: geo.size.height/2 + dy),
                                                size: geo.size, options: options)
                            } label: {
                                Image(systemName: "arrow." + direction).frame(width: 44, height: 44)
                                    .background(Color.navy, in: Capsule())
                            }.accessibilityLabel("Shift crop " + direction)
                        }
                    }
                }
                HStack(spacing: 6) {
                    Button("Skip for now") { model.finishCalibration(&options, commit: false) }
                        .buttonStyle(SplashButton(fill: .cream, compact: true))
                    if !checking && !fineTune {
                        Button("Adjust aim") { fineTune = true }
                            .buttonStyle(SplashButton(fill: .sky, compact: true))
                    }
                    Button("Looks good") { model.finishCalibration(&options, commit: true) }
                        .buttonStyle(SplashButton(compact: true))
                }.lineLimit(1).minimumScaleFactor(0.75)
            }.onDisappear { fineTune = false }
            .foregroundStyle(.white).padding(10).padding(.bottom, sideways ? 0 : 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func scopeCanvas(_ safe: EdgeInsets) -> some View {
        GeometryReader { geo in
            let strip = geo.size.width / 4
            // Equal bands keep the scope centred even with asymmetric safe areas.
            let band = sideways ? 0 : max(geo.size.height * 0.10, safe.top + 34, safe.bottom + 48)
            ZStack(alignment: .top) {
                if sideways {
                    HStack(spacing: 0) {
                        panel(left: true, inset: safe.leading).frame(width: strip)
                        Spacer()
                        panel(left: false, inset: safe.trailing).frame(width: strip)
                    }
                } else {
                    VStack(spacing: 0) {
                        readouts.padding(.top, safe.top).frame(height: band)
                        Spacer()
                        portraitFooter.padding(.bottom, safe.bottom).frame(height: band)
                    }.background(Color.navy)
                }
                ZStack {
                    Color.black
                    if let rear = model.camera?.rearFeed ?? model.transitionFeed ?? demoRear {
                        livePreview(rear, safe: EdgeInsets())
                    } else if demo {
                        DemoScene().overlay { mark }
                    }
                    scopeGuide
                    if model.zeroing && model.state == .idle {
                        calibration
                    } else if !sideways && !model.zeroing && model.state != .finishing {
                        VStack(spacing: 16) {
                            Spacer()
                            if options.zoom { zoomPill }
                            ZStack {
                                shutter
                                modsButton.frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 16)
                            }
                        }.padding(.bottom, 26)
                    }
                }
                .frame(width: sideways ? strip * 2 : geo.size.width, height: geo.size.height - 2 * band)
                .overlay { if options.shows(.corners) { scopeCorners } }
                .clipped().padding(.top, band)
            }.frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(!startingCamera && model.state != .finishing)
        .background(HardwareButtons(enabled: model.enabled && options.volume) { model.toggle() })
    }

    private func basicCamera(_ safe: EdgeInsets) -> some View {
        ZStack {
            if let rear = model.camera?.rearFeed ?? model.transitionFeed ?? demoRear {
                Viewfinder(feed: rear, turn: model.turn)
            } else if demo {
                DemoScene()
            }
            scopeGuide
            mark
            if recording || front != nil || options.raise || options.endOnMe {
                HStack(spacing: 6) {
                    if recording {
                        Circle().fill(Color.red).frame(width: 10, height: 10)
                        Text("REC")
                        Image(systemName: "mic.fill").accessibilityLabel("Microphone recording")
                    } else if options.raise {
                        Text("AUTO").accessibilityLabel("Raise to record enabled")
                    }
                    if front != nil { Image(systemName: "2.circle").accessibilityLabel("Both cameras") }
                    if options.endOnMe { Text("+ SELFIE").accessibilityLabel("Selfie after manual stop") }
                }
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.cream).padding(10).background(Color.navy.opacity(0.85), in: Capsule())
                .accessibilityElement(children: .combine)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: sideways && options.leftHanded == true ? .topTrailing : .topLeading)
                .padding(16).padding(safe).allowsHitTesting(false)
            }
            if model.state != .finishing {
                VStack(spacing: 14) {
                    zoomPill
                    shutter
                    if sideways { modsButton }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: sideways ? (options.leftHanded == true ? .leading : .trailing) : .bottom)
                .padding(20).padding(safe)
                if !sideways {
                    modsButton.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(.trailing, 14).padding(.bottom, 39).padding(safe)
                }
            }
        }
        .allowsHitTesting(!startingCamera && model.state != .finishing)
        .background(HardwareButtons(enabled: model.enabled && options.volume) { model.toggle() })
    }

    private var unsupportedPair: Bool {
        !demo && options.scope && options.filmMeToo == true && !Capture.supportsScopePair
    }

    private func frontNotice(_ safe: EdgeInsets) -> some View {
        HStack(spacing: 6) {
            Text(unsupportedPair ? "Scope · Rear camera only" : "Front paused · Rear only")
                .font(.brandDetail).multilineTextAlignment(.center)
            if !recording && !unsupportedPair {
                Button("Retry front") { Task { await model.retryFront(options) } }
                    .font(.headlineBrand(15)).frame(minHeight: 44).contentShape(Rectangle())
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 12).padding(.vertical, recording || unsupportedPair ? 7 : 0)
        .background(Color.cream, in: Capsule()).foregroundStyle(Color.warning)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, safe.top + (sideways ? 49 : advanced ? 100 : 68))
        .padding(.horizontal, sideways ? 124 : 16)
    }

    @ViewBuilder private var storageNotice: some View {
        if model.storageBlocked {
            VStack(spacing: 8) {
                Label("Free space to record", systemImage: "exclamationmark.triangle.fill")
                    .font(.headlineBrand(19))
                Text("Less than 5 seconds left. Save a clip before deleting its original.")
                    .font(.brandDetail).multilineTextAlignment(.center)
                HStack {
                    Button("Recent clips") {
                        model.refreshRecent()
                        model.showingRecent = true
                    }.buttonStyle(SplashButton(fill: .sky))
                    Button("Recheck") { model.checkStorage() }.buttonStyle(SplashButton())
                }
            }.dynamicTypeSize(...DynamicTypeSize.xLarge)
                .padding(14).frame(maxWidth: 325).foregroundStyle(Color.navy).cardSurface()
        } else {
            Label("Low storage · About \(model.remainingSeconds ?? 0)s left", systemImage: "exclamationmark.triangle.fill")
                .font(.brandDetail).padding(10).background(Color.cream, in: Capsule())
                .foregroundStyle(Color.warning).offset(y: 54).allowsHitTesting(false)
        }
    }

    var camera: some View {
        CameraCanvas(turn: model.turn) { safe in
            // Mirror the larger safe inset so rotating the phone never shifts the frame.
            let side = max(safe.leading, safe.trailing)
            let hudInsets = sideways ? EdgeInsets(top: 0, leading: side, bottom: 0, trailing: side) : safe
            ZStack {
                if !advanced && !model.zeroing && model.state != .unavailable {
                    basicCamera(safe)
                } else if scoped {
                    scopeCanvas(safe)
                } else {
                    if let rear = model.camera?.rearFeed ?? model.transitionFeed ?? demoRear {
                        livePreview(rear, safe: safe)
                            .background(HardwareButtons(enabled: model.enabled && options.volume) { model.toggle() })
                    } else if demo {
                        DemoScene().overlay { mark }
                    } else if model.state == .unavailable {
                        unavailable.padding(safe)
                    } else if model.state == .loading {
                        Color.black.overlay { mark }
                    }

                    if recording {
                        if !options.shows(.rec) {
                            Circle().fill(Color.red).frame(width: 12, height: 12)
                                .accessibilityLabel("Recording").padding(20)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .padding(hudInsets).allowsHitTesting(false)
                        }
                        recordingHUD
                            .padding(hudInsets)
                            .allowsHitTesting(false)
                    }
                    if model.state != .finishing && !model.zeroing {
                        controls.padding(recording ? hudInsets : safe)
                            .allowsHitTesting(!startingCamera)
                            .disabled(startingCamera)
                    }
                }
                if advanced && !model.zeroing && (recording || canEdit) && (options.endOnMe || (!recording && options.raise) || (recording && !scoped)) {
                    let portraitSplit = !sideways && !scoped && face == .split && front != nil
                    GeometryReader { area in
                        HStack(spacing: 6) {
                            if recording && !scoped {
                                Image(systemName: "mic.fill").accessibilityLabel("Microphone recording")
                                if front != nil { Image(systemName: "2.circle").accessibilityLabel("Both cameras") }
                            }
                            if !recording && options.raise { Text("AUTO").accessibilityLabel("Raise to record enabled") }
                            if options.endOnMe { Text("+ SELFIE").accessibilityLabel("Selfie after manual stop") }
                        }
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.cream).padding(7).background(Color.navy.opacity(0.9), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(.top, portraitSplit ? max(0, area.size.height / 3 - 38) : hudInsets.top + (sideways ? 8 : 64))
                    }.allowsHitTesting(false)
                }
                if (model.frontPaused || unsupportedPair) && !model.zeroing && (model.state == .idle || recording) {
                    frontNotice(safe)
                }
                if model.lowStorage && !model.zeroing && (recording || model.state == .idle) {
                    storageNotice
                }
                if model.state == .finishing {
                    Color.black.opacity(0.36)
                    ProgressView(model.clip == nil ? "Finishing clip…" : "Opening clip…")
                        .tint(.white).foregroundStyle(.white).padding(16)
                        .background(Color.navy, in: RoundedRectangle(cornerRadius: 16))
                }
                if model.settings {
                    ModsDrawer(options: $options, turn: model.turn, safe: safe, done: dismissMods, model: model)
                }
            }
            .animation(.snappy(duration: 0.18), value: model.settings)
        }
        .accessibilityAction(named: "Open mods") {
            if !recording && !model.zeroing { model.settings = true }
        }
    }

    @ViewBuilder
    private func livePreview(_ rear: PreviewFeed, safe: EdgeInsets) -> some View {
        let split = !scoped && face == .split && front != nil && !model.zeroing
        // Keep the rear optical centre fixed. Put the front feed opposite
        // the shutter in both rotations and before and during recording.
        Viewfinder(feed: rear, turn: model.turn)
            .overlay {
                if split, let front {
                    GeometryReader { geo in
                        Viewfinder(feed: front, turn: model.turn)
                            .frame(width: sideways ? geo.size.width / 3 : geo.size.width,
                                   height: sideways ? geo.size.height : geo.size.height / 3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            }
            .overlay { mark }
        .overlay(alignment: sideways && recording ? .leading : .topTrailing) {
            if !scoped && face == .bubble && !model.zeroing, let front {
                Viewfinder(feed: front, turn: model.turn)
                    .frame(width: 92, height: 92).clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.cream, lineWidth: 3))
                    .padding(.leading, sideways && recording ? max(safe.leading, safe.trailing) + 48 : 0)
                    .padding(.trailing, sideways && recording ? 0 : safe.trailing + 18)
                    .padding(.top, sideways && recording ? 0 : safe.top + (sideways ? 14 : 72))
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var mark: some View {
        if scoped { crosshair }
    }

    private var crosshair: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height) * options.ink.size / 100
            Image(decorative: options.ink.artwork(), scale: 1)
                .resizable().frame(width: side, height: side)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }.allowsHitTesting(false)
    }

    private var unavailable: some View {
        ZStack {
            SplashBackdrop()
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 15) {
                        CameraMark(side: 112)
                        BrandTitle(text: "Splashy Cam", size: 40)
                        Text(model.problem).font(.brandLabel).multilineTextAlignment(.center)
                        Button("Retry", action: restart).buttonStyle(SplashButton())
                        #if !targetEnvironment(simulator)
                        Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                            .font(.brandLabel).underline()
                        #endif
                    }
                    .foregroundStyle(Color.navy).padding(26).cardSurface().padding(28)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
            }
        }
    }

    func dismissMods() {
        // Keep recording disabled until Off has detached the front camera.
        guard !demo else { model.settings = false; return }
        Task {
            guard model.settings else { return }
            model.settings = false
            await model.applySettings(options)
            model.refreshSight(options)
            if model.state != .idle { model.zeroing = false }
        }
    }

    var recording: Bool { demoRecording || model.state == .recording || model.state == .starting }
    private var startingCamera: Bool { model.state == .loading && !demo }
    private var canEdit: Bool { !recording && (model.state == .idle || demo || startingCamera) }

    private var recordingHUD: some View {
        let take = demo ? Take(dual: front != nil, turn: model.turn, date: model.startTime) : model.info
        let plan = Plan(take: take, options: options, layout: .stats, cut: Cut())
        return TimelineView(.periodic(from: take.date, by: options.timer ? 0.1 : 1)) { tick in
            let elapsed = demo ? 7 : max(0, tick.date.timeIntervalSince(take.date))
            Canvas { graphics, size in
                let scale = size.width / (sideways ? 1920 : 1080)
                guard scale > 0 else { return }
                let canvas = CGSize(width: size.width / scale, height: size.height / scale)
                graphics.withCGContext { context in
                    context.scaleBy(x: scale, y: scale)
                    UIGraphicsPushContext(context)
                    defer { UIGraphicsPopContext() }
                    plan.drawStats(.fixed, canvas: canvas, live: true)
                    plan.drawStats(.timer, elapsed: elapsed, canvas: canvas)
                    plan.drawStats(.clock, elapsed: elapsed, canvas: canvas)
                }
            }
        }
    }

    var controls: some View {
        let margin: CGFloat = 18
        return ZStack {
            if !recording && options.clock {
                TimelineView(.periodic(from: .now, by: 1)) { time in
                    Text(StatsTime.stamp(time.date)).statusBadge()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            if canEdit || model.state == .unavailable {
                Button { model.settings = true } label: {
                    Image(systemName: "gearshape.fill").toolBubble()
                }
                .accessibilityLabel("Mods")
                .padding(.top, sideways && options.clock ? 50 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: sideways ? .topLeading : .topTrailing)
            }
            if model.camera != nil || demo || startingCamera {
                GeometryReader { geometry in
                    // Reserve the same bottom band used by the Stats renderer.
                    let width = geometry.size.width + 2 * margin
                    let statsHeight = (1920 - Plan.statsCard.minY) * width / 1080
                    let aboveStats = recording && !sideways ? statsHeight : 0
                    let rightStack = recording && sideways
                    let timerInset = width * 264 / 1920 - margin
                    let centerX = rightStack ? geometry.size.width - max(72, timerInset) : geometry.size.width / 2
                    let shutterY = sideways ? geometry.size.height / 2 + (recording && options.zoom ? 18 : 0)
                                            : geometry.size.height - aboveStats - 43
                    if options.zoom {
                        let zoomY = sideways && !recording ? geometry.size.height - 26 : shutterY - 87
                        zoomPill.position(x: centerX, y: zoomY)
                    }
                    shutter.position(x: sideways && !recording ? geometry.size.width - 43 : centerX, y: shutterY)
                }
            }
        }
        .padding(.horizontal, margin).padding(.top, 10).padding(.bottom, 14)
        .foregroundStyle(.white)
    }

    var zoomPill: some View { zoomButtons(compact: scoped && sideways && Capture.teleZoom != nil) }

    private func zoomButtons(compact: Bool) -> some View {
        let base = model.camera?.base ?? 0.5
        let maximum = base * (model.camera?.maxZoom ?? 6)
        let current = demo ? 1 : base * model.factor
        let hasUltra = Capture.available.contains { $0.deviceType == Capture.ultraType }
        let stops = ([CGFloat(0.5),1,2] + [Capture.teleZoom].compactMap { $0 }).filter {
            ($0 != 0.5 || hasUltra || demo) && (!recording || $0 >= base) && $0 <= maximum + 0.001
        }
        let isPreset = stops.contains { abs($0 - current) < 0.005 }
        let columns = Array(repeating: GridItem(.fixed(44), spacing: 1), count: compact ? 2 : max(1, stops.count))
        return LazyVGrid(columns: columns, spacing: 5) {
            ForEach(stops,id: \.self) { value in
                let active = abs(value - current) < 0.005
                Button { model.select(value, options: options) } label: {
                    Text(String(format: "%g×", value))
                        .font(.headlineBrand(16)).lineLimit(1).minimumScaleFactor(0.65)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .foregroundStyle(Color.navy)
                        .frame(width: 40,height: 40)
                        .background(active ? Color.sky : .clear, in: Circle())
                        .overlay { if active { Circle().strokeBorder(Color.navy, lineWidth: 2) } }
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }.frame(width: CGFloat(columns.count * 45 - 1)).padding(4)
            .sticker(RoundedRectangle(cornerRadius: 26), fill: .cream)
            .overlay(alignment: sideways && recording && !scoped ? .leading : .top) {
                if !isPreset && (!advanced || !scoped) {
                    Text(String(format: "%.2f×", current))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.cream).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.navy, in: Capsule())
                        .fixedSize()
                        .offset(x: sideways && recording && !scoped ? -72 : 0,
                                y: sideways && recording && !scoped ? 0 : -23)
                        .allowsHitTesting(false)
                }
            }
    }
    var shutter: some View {
        Circle().fill(Color.cream).frame(width: 86, height: 86)
            .sticker(Circle(), fill: .cream, depth: 4, line: 3)
            .overlay {
                RoundedRectangle(cornerRadius: recording ? 10 : 33)
                    .fill(Color.red)
                    .frame(width: recording ? 38 : 66, height: recording ? 38 : 66)
                    .overlay {
                        RoundedRectangle(cornerRadius: recording ? 10 : 33)
                            .strokeBorder(Color.navy, lineWidth: 3)
                        if !recording {
                            Circle().trim(from: 0.58, to: 0.70)
                                .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                .padding(10)
                        }
                    }
            }
            .animation(.snappy, value: recording)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { event in
                if initialZoom == nil { initialZoom = model.factor }
                let up = -event.translation.height
                if abs(up) >= 32 && abs(up) > abs(event.translation.width) && !dragged && (model.state == .recording || up > 0) {
                    dragged = true
                    if model.state == .idle { model.start(auto: false) }
                }
                if dragged { model.zoom((initialZoom ?? 1) * pow(2, up / 125)) }
            }.onEnded {
                let movement = hypot($0.translation.width, $0.translation.height)
                if !dragged && movement < 32 { model.toggle() }
                initialZoom = nil
                dragged = false
            })
            .opacity(model.storageBlocked || model.state == .finishing ? 0.35 : 1)
            .disabled(model.storageBlocked || model.state == .finishing)
            .accessibilityLabel(recording ? "Stop recording" : "Record")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.toggle() }
    }

}

// Neutral stand-in used only by the simulator screenshot launch argument.
struct DemoScene: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment:.topLeading) {
                Color(red:0.166, green:0.19, blue:0.21)
                Rectangle().fill(.black.opacity(0.19)).frame(width:w*0.16,height:h*0.30).offset(x:w*0.08,y:h*0.36)
                Rectangle().fill(.white.opacity(0.08)).frame(width:w*0.34,height:h*0.33).offset(x:w*0.58,y:h*0.30)
                Rectangle().fill(.black.opacity(0.35)).frame(height:h*0.38).offset(y:h*0.62)
            }.clipped()
        }
    }
}

private extension View {
    func statusBadge() -> some View {
        font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(Color.cream)
            .padding(.horizontal, 10).frame(minHeight: 32)
            .background(Color.navy.opacity(0.82), in: RoundedRectangle(cornerRadius: 9))
    }
}


private struct MountGuide: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            position("Side", turn: 0)
            position("Top · left", turn: 1)
            position("Top · right", turn: -1)
        }.padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mount upright on the side, or sideways on top with the cameras on either end.")
    }

    private func position(_ title: String, turn: Int) -> some View {
        VStack(spacing: 8) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 6).fill(Color.sky)
                    .frame(width: 32, height: 30).sticker(RoundedRectangle(cornerRadius: 6))
                    .offset(x: turn == 0 ? 22 : 0)
                RoundedRectangle(cornerRadius: 8).fill(Color.navy)
                    .frame(width: 36, height: 70)
                    .overlay(alignment: .topLeading) {
                        Circle().fill(Color.tangerine).frame(width: 11, height: 11).padding(5)
                    }
                    .rotationEffect(.degrees(-90 * Double(turn)))
                    .offset(x: turn == 0 ? -15 : 0, y: turn == 0 ? 0 : -15)
            }.frame(maxWidth: .infinity)
            Text(title).font(.brandDetail)
        }
    }
}
