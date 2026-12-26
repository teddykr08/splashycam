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
            if let url = model.clip, model.state == .review || model.state == .edit {
                Review(action: model.action, url: url, take: model.info, options: $options, editing: model.state == .edit, edit: { model.state = .edit }, done: {
                    model.clip = nil
                    Clips.clear()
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
                                HStack(spacing: 16) {
                                    Circle().fill(.red).frame(width: 16, height: 16)
                                    Text("You’re on").font(.headlineBrand(28))
                                    Text(String(count)).font(.headlineBrand(42)).monospacedDigit()
                                }
                                .foregroundStyle(Color.cream).padding(.horizontal, 22).padding(.vertical, 8)
                                .background(Color.navy.opacity(0.9), in: Capsule())
                                .frame(maxHeight: .infinity, alignment: .top).padding(.top, 16).padding(safe)
                            }
                        } else {
                            ProgressView("Saving clip…").tint(.white).foregroundStyle(.white)
                        }
                        Button(action: model.stopEnding) {
                            HStack {
                                RoundedRectangle(cornerRadius: 5).fill(.red).frame(width: 23, height: 23)
                                Text("Stop")
                            }
                        }.buttonStyle(SplashButton(fill: .cream))
                            .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 22).padding(safe)
                    }
                    .background(HardwareButtons(enabled: options.volume, action: model.stopEnding))
                }
            } else {
                camera
            }
        }
        .statusBarHidden()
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
            do { try await RecentClips.shared.recover() }
            catch { model.recentError = error.localizedDescription }
            model.refreshRecent()
            #if DEBUG && targetEnvironment(simulator)
            let args = CommandLine.arguments
            if args.contains("-demo") {
                demo = true
                if args.contains("-handheld") { options.sightEnabled = false }
                demoRecording = args.contains("-recording")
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
            await model.open(options)
        }
        .onChange(of: phase) { _, value in
            if value == .background { model.background() }
            if value == .active && !model.active {
                model.active = true
                if !model.settings && [.loading, .unavailable].contains(model.state) { restart() }
            }
        }
        .onChange(of: options) { previous, value in
            value.persist()
            if previous.sightEnabled != value.sightEnabled { model.refreshSight(value) }
            // Warm the selected preview while the drawer is still open.
            if value.look != previous.look {
                model.camera?.updatePreview(look: value.look)
            }
        }
    }

    private var storagePollInterval: Int { phase == .active ? (recording ? 2 : 10) : 0 }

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
            Circle().fill(recording ? Color.red : Color.cream.opacity(0.4)).frame(width: 11, height: 11)
            Text("REC")
            if front != nil { Image(systemName: "2.circle") }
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
                        timer
                        stripFace
                        Spacer()
                        metric("ZOOM", String(format: "%.2g×", (model.camera?.base ?? 1) * model.factor))
                        Spacer()
                        metric("FILTER", options.look.rawValue)
                        Spacer()
                        clock
                    }.padding(.vertical, front == nil ? 36 : 10)
                } else {
                    HStack {
                        recLabel
                        Spacer()
                        stripFace
                        Spacer()
                        timer
                    }.padding(.horizontal, 22)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Color.cream)
        }
    }

    private var portraitFooter: some View {
        HStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                Text(StatsTime.stamp(tick.date))
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
            }
            Spacer(minLength: 0)
            metric("ZOOM", String(format: "%.2g×", (model.camera?.base ?? 1) * model.factor))
            Spacer(minLength: 0)
            metric("FILTER", options.look.rawValue)
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .foregroundStyle(Color.cream).padding(.horizontal, 22)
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
                    ViewThatFits(in: .horizontal) {
                        zoomPill.fixedSize()
                        zoomButtons(compact: true).fixedSize()
                    }.frame(maxHeight: .infinity)
                    shutter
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
            let checking = !model.sightMessage.isEmpty
            Color.clear.contentShape(Rectangle()).onTapGesture { point in
                model.calibrate(point, size: geo.size, options: &options)
            }
            VStack {
                Text(checking ? model.sightMessage : "Mount your phone. Aim about 5 m away, spray, then tap where the water hit.")
                    .multilineTextAlignment(.center).font(.brandLabel).padding(10)
                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 16))
                    .allowsHitTesting(false)
                Spacer()
                HStack(spacing: 6) {
                    if checking {
                        ForEach(["left", "up", "down", "right"], id: \.self) { direction in
                            Button {
                                let dx: CGFloat = direction == "left" ? -2 : direction == "right" ? 2 : 0
                                let dy: CGFloat = direction == "up" ? -2 : direction == "down" ? 2 : 0
                                model.calibrate(CGPoint(x: geo.size.width/2 + dx, y: geo.size.height/2 + dy),
                                                size: geo.size, options: &options)
                            } label: {
                                Image(systemName: "arrow." + direction).frame(width: 40, height: 44)
                                    .background(Color.navy, in: Capsule())
                            }.accessibilityLabel("Shift crop " + direction)
                        }
                    }
                    Button(checking ? "Done" : "Cancel") {
                        model.zeroing = false
                        model.sightMessage = ""
                    }.buttonStyle(SplashButton(compact: true))
                }
            }.foregroundStyle(.white).padding(10).padding(.bottom, sideways ? 0 : 32)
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
                    if model.zeroing && model.state == .idle {
                        calibration
                    } else if !sideways && !model.zeroing {
                        VStack(spacing: 16) {
                            Spacer()
                            zoomPill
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

    var camera: some View {
        CameraCanvas(turn: model.turn) { safe in
            // Mirror the larger safe inset so rotating the phone never shifts the frame.
            let side = max(safe.leading, safe.trailing)
            let hudInsets = sideways ? EdgeInsets(top: 0, leading: side, bottom: 0, trailing: side) : safe
            ZStack {
                if scoped {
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
                if model.lowStorage && !model.zeroing && model.state != .unavailable {
                    Label("Low storage · Recording may stop", systemImage: "exclamationmark.triangle.fill")
                        .font(.brandDetail).padding(10).background(Color.cream, in: Capsule())
                        .foregroundStyle(Color.warning).offset(y: 54).allowsHitTesting(false)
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
        // Keep the rear optical centre at screen centre even in Split.
        Viewfinder(feed: rear, turn: model.turn)
            .overlay {
                if split, let front {
                    GeometryReader { geo in
                        Viewfinder(feed: front, turn: model.turn)
                            .frame(width: sideways ? geo.size.width / 3 : geo.size.width,
                                   height: sideways ? geo.size.height : geo.size.height / 3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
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
                    plan.drawStats(.fixed, canvas: canvas)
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
                    let splitPortrait = !sideways && face == .split && front != nil
                    let rightStack = recording && (sideways || splitPortrait)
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
        let selected = stops.min { abs($0-current) < abs($1-current) }
        let columns = Array(repeating: GridItem(.fixed(40), spacing: 5), count: compact ? 2 : max(1, stops.count))
        return LazyVGrid(columns: columns, spacing: 5) {
            ForEach(stops,id: \.self) { value in
                let active = value == selected
                Button { model.select(value, options: options) } label: {
                    Text(active ? String(format:"%.2g×", current) : String(format:"%g", value))
                        .font(.headlineBrand(16)).minimumScaleFactor(0.65)
                        .foregroundStyle(Color.navy)
                        .frame(width: 40,height: 40)
                        .background(active ? Color.sky : .clear, in: Circle())
                        .overlay { if active { Circle().strokeBorder(Color.navy, lineWidth: 2) } }
                }
            }
        }.frame(width: CGFloat(columns.count * 45 - 5)).padding(6)
            .sticker(RoundedRectangle(cornerRadius: 26), fill: .cream)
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
                if abs(up) > 10 && !dragged {
                    dragged = true
                    if model.state == .idle { model.start(auto: false) }
                }
                if dragged { model.zoom((initialZoom ?? 1) * pow(2, up / 125)) }
            }.onEnded { _ in
                if !dragged { model.toggle() }
                initialZoom = nil
                dragged = false
            })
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
