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
                Image(decorative: frame, scale: 1, orientation: turn == 0 ? .up : (turn > 0 ? .left : .right))
                    .resizable().scaledToFill()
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

struct CameraScreen: View {
    @StateObject private var model = CameraModel()
    @State private var options = Options.load()
    @State private var demo = false
    @State private var demoRecording = false
    @State private var demoRear: PreviewFeed?
    @State private var demoFront: PreviewFeed?
    @State private var demoFace: Face?
    private var face: Face { demoFace ?? options.face }
    private var front: PreviewFeed? { model.camera?.frontFeed ?? demoFront }
    private var sideways: Bool { model.turn != 0 }
    @Environment(\.scenePhase) private var phase
    @State private var initialZoom: CGFloat?
    @State private var dragged = false
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let url = model.clip, model.state == .review || model.state == .edit {
                Review(url: url, take: model.info, options: $options, editing: model.state == .edit, edit: { model.state = .edit }, done: {
                    model.clip = nil
                    Clips.clear()
                    restart()
                })
            } else {
                camera
            }
        }
        .statusBarHidden()
        .task {
            #if DEBUG && targetEnvironment(simulator)
            let args = CommandLine.arguments
            if args.contains("-demo") {
                demo = true
                demoRecording = args.contains("-recording")
                model.settings = args.contains("-mods") || args.contains("-editor")
                model.previewing = args.contains("-previewStyle")
                if args.contains("-sideways") { model.turn = 1 }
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
                if !model.settings && !model.previewing && [.loading, .unavailable].contains(model.state) { restart() }
            }
        }
        .sheet(isPresented: $model.previewing, onDismiss: {
            if model.active && model.camera == nil && !demo { restart() }
        }) {
            CameraEditor(ink: $options.ink, enabled: $options.decoration, turn: model.turn)
        }
        .onChange(of: options) { previous, value in
            value.persist()
            // Warm the selected preview while the drawer is still open.
            if value.look != previous.look {
                model.camera?.updatePreview(look: value.look)
            }
        }
    }

    func restart() {
        guard !demo else { return }
        model.state = .loading
        Task { await model.open(options) }
    }

    var camera: some View {
        CameraCanvas(turn: model.turn) { safe in
            ZStack {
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

                if model.state != .finishing {
                    controls.padding(safe)
                        .allowsHitTesting(!startingCamera)
                        .disabled(startingCamera)
                }
                if model.settings {
                    Color.navy.opacity(0.62).onTapGesture { dismissMods() }
                    Mods(options: $options, turn: model.turn, done: dismissMods)
                        .frame(maxWidth: 370)
                        .padding(.top, safe.top).padding(.bottom, safe.bottom)
                        .padding(.trailing, safe.trailing)
                        .background(Color.cream)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityAddTraits(.isModal)
                        .transition(.move(edge: .trailing))
                }
            }
            .animation(.snappy(duration: 0.18), value: model.settings)
        }
        .accessibilityAction(named: "Open mods") {
            if !recording { model.settings = true }
        }
    }

    @ViewBuilder
    private func livePreview(_ rear: PreviewFeed, safe: EdgeInsets) -> some View {
        let split = face == .split && front != nil
        let layout = sideways ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            Viewfinder(feed: rear, turn: model.turn)
                .overlay { mark }
            if split, let front {
                Viewfinder(feed: front, turn: model.turn)
            }
        }
        .overlay(alignment: .topTrailing) {
            if face == .bubble, let front {
                Viewfinder(feed: front, turn: model.turn)
                    .frame(width: 92, height: 92).clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.cream, lineWidth: 3))
                    .padding(.trailing, safe.trailing + 18)
                    .padding(.top, safe.top + (sideways ? 14 : 72))
                    .allowsHitTesting(false)
            }
        }
    }

    private var mark: some View {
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
        }
    }

    var recording: Bool { demoRecording || model.state == .recording || model.state == .starting }
    private var startingCamera: Bool { model.state == .loading && !demo }
    private var canEdit: Bool { !recording && (model.state == .idle || demo || startingCamera) }

    var controls: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 10) {
                if recording {
                    HStack(spacing: 6) {
                        Circle().fill(.red).frame(width: 10, height: 10)
                        if options.timer {
                            Text("REC")
                            if demo { Text("0:07") }
                            else { Text(model.startTime, style: .timer).fixedSize() }
                        }
                        if front != nil { Image(systemName: "2.circle.fill") }
                    }.statusBadge()
                }
                if options.clock {
                    TimelineView(.periodic(from: .now, by: 1)) { time in
                        Text(time.date, style: .time).statusBadge()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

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
                if options.zoom {
                    let stacked = !sideways && face == .split && front != nil
                    zoomPill.padding(.bottom, sideways || stacked ? 0 : 104)
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: stacked ? .center : .bottom)
                }
                shutter.frame(maxWidth: .infinity, maxHeight: .infinity,
                              alignment: sideways ? .trailing : .bottom)
                if canEdit {
                    styleButton.padding(.trailing, sideways ? 20 : 24)
                        .padding(.bottom, sideways ? 0 : 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 14)
        .foregroundStyle(.white)
    }

    var styleButton: some View {
        Button {
            model.previewing = true
        } label: {
            Image(systemName: "paintpalette.fill")
                .toolBubble(.sky)
                .overlay(alignment: .bottomTrailing) {
                    if options.decoration {
                        Circle().fill(Color(uiColor: options.ink.ui)).frame(width: 12, height: 12)
                            .overlay(Circle().stroke(Color.navy, lineWidth: 2))
                    }
                }
        }.accessibilityLabel("Edit crosshair")
    }
    var zoomPill: some View {
        let base = model.camera?.base ?? 0.5
        let maximum = base * (model.camera?.maxZoom ?? 6)
        let current = demo ? 1 : base * model.factor
        let stops = [CGFloat(0.5),1,2,3].filter { $0 >= base && $0 <= maximum + 0.001 }
        let selected = stops.min { abs($0-current) < abs($1-current) }
        return HStack(spacing: 5) {
            ForEach(stops,id: \.self) { value in
                let active = value == selected
                Button { model.zoom(value / base) } label: {
                    Text(active ? String(format:"%.2g×", current) : String(format:"%g", value))
                        .font(.headlineBrand(16)).minimumScaleFactor(0.65)
                        .foregroundStyle(Color.navy)
                        .frame(width: 40,height: 40)
                        .background(active ? Color.sky : .clear, in: Circle())
                        .overlay { if active { Circle().strokeBorder(Color.navy, lineWidth: 2) } }
                }
            }
        }.padding(6).sticker(Capsule(), fill: .cream)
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
        font(.brandLabel).monospacedDigit().foregroundStyle(Color.navy)
            .padding(.horizontal, 14).frame(minHeight: 38)
            .sticker(Capsule(), fill: .cream, depth: 2)
    }
}
