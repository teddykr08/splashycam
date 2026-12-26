import SwiftUI
import AVKit

struct Share: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct Review: View {
    let action: CameraModel.ClipAction?
    let url: URL
    let take: Take
    @Binding var options: Options
    let editing: Bool
    let edit: () -> Void
    let done: () -> Void
    @State private var player = AVPlayer()
    @State private var duration = 0.0
    @State private var cut = Cut()
    @State private var bubbleLeft = false
    @State private var layout = Layout.stats
    @State private var busy = false
    @State private var playing = false
    @State private var choosing = false
    @State private var adjustingSlow = false
    @State private var problem = ""
    @State private var silent = false
    @State private var shared: URL?
    @State private var showingShare = false
    @State private var confirmLeave = false
    @State private var editInk = false
    @State private var loading = true
    @State private var confirmDiscard = false
    @State private var failed = false
    @State private var generation = 0
    @State private var wideOverride: Bool?
    @State private var resumePosition: CMTime?
    @State private var fillOverride: Bool?
    @State private var endingFailed = false
    @State private var saveFailed = false
    @State private var expanded = false
    @State private var viewingTurn = 0
    @State private var full = false
    @State private var ending: Ending?
    @State private var includeEnding = true
    private var endingLength: Double {
        guard includeEnding, let ending else { return 0 }
        return (Ending.splash + ending.range.duration).seconds
    }
    var plan: Plan {
        Plan(take: take, options: options, layout: layout, cut: cut, wideOverride: wideOverride,
             full: full, ending: includeEnding ? ending : nil, bubbleLeft: bubbleLeft, fillOverride: fillOverride)
    }

    private func followPhone() {
        switch UIDevice.current.orientation {
        case .landscapeLeft: viewingTurn = 1
        case .landscapeRight: viewingTurn = -1
        case .portrait: viewingTurn = 0
        default: break
        }
    }

    var body: some View {
        ZStack {
            if failed {
                CameraChoice(title: endingFailed ? "Couldn’t preview with ending" : "Couldn’t load your clip",
                             message: "Try again to reopen this recording. Your edits will stay in place.") {
                    Button("Try Again", action: refresh).buttonStyle(SplashButton())
                    if endingFailed {
                        Button("Continue without ending") {
                            includeEnding = false
                            refresh()
                        }.buttonStyle(SplashButton(fill: .cream))
                    }
                    Button("Leave review", role: .destructive) { confirmDiscard = true }
                        .foregroundStyle(Color.warning).buttonStyle(SplashButton(fill: .cream))
                }
            } else {
                if expanded || viewingTurn != 0 {
                    largePreview
                } else {
                    reviewContent
                }
            }
        }
        .alert("Discard edits? The original stays in Recent clips until it expires.", isPresented: $confirmDiscard) {
            Button("Cancel", role: .cancel) {}
            Button("Leave review", role: .destructive) { done() }
        }
        .confirmationDialog("Leave review? The original stays in Recent clips until it expires.",isPresented:$confirmLeave,titleVisibility:.visible) {
            Button("Leave review",role:.destructive) { pause(); player.replaceCurrentItem(with:nil); done() }
        }
        .alert("Couldn’t save the clip", isPresented: $saveFailed) {
            Button("Retry") { save() }
            if includeEnding && ending != nil {
                Button("Save without ending") { save(omitEnding: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text(problem) }
        .sheet(isPresented:$showingShare,onDismiss:done) { if let shared { Share(url:shared) } }
        .sheet(isPresented:$editInk,onDismiss:{ refresh() }) { InkEditor(ink: $options.ink, enabled: $options.decoration) }
        .task(id: generation) { await loadPreview() }
        .onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemDidPlayToEndTime)) { event in
            if let item = event.object as? AVPlayerItem, item === player.currentItem {
                pause(); player.seek(to:.zero)
            }
        }
        .onAppear {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            followPhone()
            #if DEBUG && targetEnvironment(simulator)
            if CommandLine.arguments.contains("-fullReview") { viewingTurn = take.turn }
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            if !busy && !editInk && !showingShare { followPhone() }
        }
        .onDisappear {
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
            pause()
        }
    }

    private var previewSurface: some View {
        PlayerSurface(player: player)
            .aspectRatio(plan.size, contentMode: .fit)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var largePreview: some View {
        CameraCanvas(turn: viewingTurn) { safe in
            ZStack {
                Color.black
                PlayerSurface(player: player).aspectRatio(plan.size, contentMode: .fit)
                if loading { ProgressView().tint(.white) }
                else if !playing {
                    Image(systemName: "play.fill").toolBubble(.tangerine)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(safe).padding(14)
                }
            }
            .contentShape(Rectangle()).onTapGesture { playback() }
            .accessibilityLabel(playing ? "Pause" : "Play selection")
            .accessibilityAction { playback() }
            .overlay(alignment: .top) {
                if !playing && viewingTurn != 0 {
                    formatPicker.frame(width: 272).background(Color.cream, in: Capsule())
                        .padding(safe).padding(14)
                }
            }
            .overlay(alignment: .topLeading) {
                Button {
                    expanded = false
                    viewingTurn = 0
                } label: { Image(systemName: "arrow.down.right.and.arrow.up.left").toolBubble() }
                .accessibilityLabel("Return to review")
                .padding(safe).padding(14).opacity(playing ? 0 : 1)
            }
        }
    }

    private var formatPicker: some View {
        Picker("Video format", selection: Binding(get: { plan.wide }, set: { value in
            wideOverride = value
            refresh()
        })) {
            Text("Vertical  9:16").tag(false)
            Text("Landscape  16:9").tag(true)
        }.pickerStyle(.segmented).padding(.horizontal, 18)
    }

    private var reviewContent: some View {
        VStack(spacing: 10) {
            HStack {
                BrandTitle(text: choosing ? "save as" : (editing ? "edit clip" : "review"))
                Spacer()
                Text(String(format: "%.1f s", cut.duration + endingLength))
                    .font(.headlineBrand(17)).monospacedDigit()
                    .padding(.horizontal, 14).frame(minHeight: 34)
                    .sticker(Capsule(), fill: .sky, depth: 2, line: 2)
            }.padding(.horizontal, 20).padding(.top, 6)
            formatPicker
            if take.scope != nil || plan.wide != (take.turn != 0) || plan.hasFace {
                HStack(spacing: 10) {
                    if take.scope != nil {
                        Picker("Framing", selection: $full) {
                            Text("Scope").tag(false)
                            Text("Full").tag(true)
                        }.onChange(of: full) { _,_ in refresh() }
                    }
                    if !plan.scoped {
                        Picker("Picture size", selection: Binding(get: { plan.fillsRear }, set: { value in
                            fillOverride = value
                            refresh()
                        })) {
                            Text("Fit").tag(false)
                            Text("Fill").tag(true)
                        }
                        .disabled(plan.wide == (take.turn != 0) && !layout.split)
                    }
                }.pickerStyle(.segmented).padding(.horizontal, 18)
            }
            previewSurface
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .leading) {
                    Group {
                        if loading { ProgressView().tint(.navy).padding().background(Color.cream, in: Circle()) }
                        else if !playing { Image(systemName: "play.fill").toolBubble(.tangerine) }
                    }.padding(.leading, 6)
                }
                .padding(.horizontal, 16)
                .contentShape(Rectangle()).onTapGesture { playback() }
                .accessibilityLabel(playing ? "Pause" : "Play selection")
                .accessibilityAddTraits(.isButton).accessibilityAction { playback() }
                .overlay(alignment: .topTrailing) {
                    Button { expanded = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").toolBubble()
                    }.padding(.trailing, 22).padding(.top, 6).accessibilityLabel("Full screen")
                }
            if silent { Text("This clip has no audio.").font(.brandDetail).foregroundStyle(Color.warning) }
            VStack(spacing:12) {
                if choosing && ending != nil {
                    Toggle("Include my ending", isOn: $includeEnding)
                        .tint(.sky).onChange(of: includeEnding) { _, _ in refresh() }
                }
                if choosing { layouts }
                else if editing { trim }
                HStack(spacing: 12) {
                    Button {
                        if choosing { choosing = false }
                        else if action != nil { pause(); done() }
                        else { confirmLeave = true }
                    } label: {
                        Text(choosing ? "back" : (action == nil ? "leave review" : "done"))
                            .foregroundStyle(choosing ? Color.navy : Color.warning)
                            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                    }.buttonStyle(SplashButton(fill: .cream))
                    Button {
                        pause()
                        if choosing { save() }
                        else if editing { choosing = true }
                        else { edit() }
                    } label: {
                        Text(choosing ? "save to camera roll" : (editing ? "save as" : "edit"))
                            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                    }.buttonStyle(SplashButton())
                        .frame(minWidth: choosing ? 190 : 120)
                        .disabled(loading || duration == 0)
                }
            }.padding(15).cardSurface().padding(.horizontal, 16).padding(.vertical, 6)
        }
        .font(.brandLabel).foregroundStyle(Color.navy)
        .background(SplashBackdrop()).tint(.navy).disabled(busy)
        .overlay { if busy { ProgressView("Saving to Photos…").padding(24).cardSurface() } }
    }

    func layoutSymbol(_ choice: Layout) -> String {
        switch choice {
        case .stats: return "chart.bar.fill"
        case .clean, .original: return plan.wide ? "rectangle" : "rectangle.portrait"
        case .bubble: return "person.crop.circle"
        case .reaction: return plan.wide ? "rectangle.split.2x1" : "rectangle.split.1x2"
        }
    }

    private func layoutTitle(_ choice: Layout) -> String {
        guard take.dual else { return choice.rawValue }
        switch choice {
        case .stats: return "Stats"
        case .reaction: return take.scope != nil ? Face.split.rawValue : "Reaction"
        default: return choice.rawValue.capitalized
        }
    }

    var layouts: some View {
        VStack(spacing:6) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(Layout.allCases.filter { $0 != .original && (plan.hasFace || ($0 != .reaction && $0 != .bubble)) }, id: \.self) { choice in
                    Button {
                        layout = choice
                        refresh()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: layoutSymbol(choice)).frame(width: 24).accessibilityHidden(true)
                            Text(layoutTitle(choice)).font(.headlineBrand(17)).lineLimit(1).minimumScaleFactor(0.7)
                            Spacer()
                            Image(systemName: "checkmark.circle.fill")
                                .opacity(layout == choice ? 1 : 0).accessibilityHidden(true)
                        }.padding(.horizontal,8).frame(minHeight:44)
                            .sticker(RoundedRectangle(cornerRadius: 15),
                                     fill: layout == choice ? .sky : .cream, depth: 0, line: 2)
                    }.foregroundStyle(Color.navy)
                    .accessibilityAddTraits(layout == choice ? .isSelected : [])
                }
            }
            if plan.hasFace && take.scope != nil {
                ZStack {
                    if layout == .bubble {
                        Picker("Bubble corner", selection: $bubbleLeft) {
                            Text("Upper left").tag(true)
                            Text("Upper right").tag(false)
                        }.pickerStyle(.segmented).onChange(of: bubbleLeft) { _, _ in refresh() }
                    } else {
                        Text(layout == .reaction ? "Rear and front cameras" : "Rear camera only")
                            .font(.brandDetail).foregroundStyle(Color.navy.opacity(0.75))
                    }
                }.frame(height: 32)
            }
            if take.scope != nil {
                HStack {
                    Toggle("crosshair in the clip",isOn:$options.decoration).font(.brandLabel).tint(.sky)
                        .onChange(of:options.decoration) { _,_ in refresh() }
                    Button("edit") { pause(); editInk = true }.buttonStyle(SplashButton(fill: .cream, compact: true))
                }
            }
            if take.turn != 0 { Text("Also saves a plain landscape copy.").font(.brandDetail) }
        }
    }
    var trim: some View {
        VStack(spacing:12) {
            Picker("Select range",selection:$adjustingSlow) {
                Text("Trim").tag(false)
                Text("Slow-mo").tag(true)
            }.pickerStyle(.segmented)
            if !adjustingSlow && cut.speed != 1 {
                HStack {
                    Text(String(format: "Slow-mo · %g×", cut.speed)).font(.brandLabel)
                    Spacer()
                    Button("Reset speed") { cut.speed = 1; refreshTimeline() }
                        .buttonStyle(SplashButton(fill: .cream, compact: true))
                }
            }
            if adjustingSlow {
                Picker("Playback speed",selection:$cut.speed) {
                    Text("1×").tag(1.0)
                    Text("0.5×").tag(0.5)
                    Text("0.25×").tag(0.25)
                }.pickerStyle(.segmented).onChange(of:cut.speed) { _,_ in refreshTimeline() }
            }
            HStack {
                Text(String(format:"%.2fs",adjustingSlow ? cut.from : cut.start))
                Spacer()
                Button(playing ? "pause" : "preview selection") { playback() }.buttonStyle(SplashButton(fill: .cream, compact: true)).disabled(loading)
                Spacer()
                Text(String(format:"%.2fs",adjustingSlow ? cut.to : cut.end))
            }.font(.brandDetail.monospacedDigit())
            GeometryReader { geo in
                let width = max(1, geo.size.width - 52)
                let lo = width * (adjustingSlow ? cut.from : cut.start) / max(0.001,duration)
                let hi = width * (adjustingSlow ? cut.to : cut.end) / max(0.001,duration)
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius: 12).fill(Color.cream)
                    HStack(spacing:0) {
                        ForEach(0..<41,id:\.self) { i in
                            Rectangle().fill(Color.navy.opacity(0.55)).frame(width:1,height:i%5 == 0 ? 22 : 10).frame(maxWidth:.infinity)
                        }
                    }
                    Rectangle().fill(Color.sky.opacity(0.35)).frame(width:max(0,hi-lo)).offset(x:lo+26)
                    handle(true,width:width).offset(x:lo)
                    handle(false,width:width).offset(x:hi+26)
                }.coordinateSpace(name:"strip")
            }.frame(height:46)
        }
    }
    func handle(_ first: Bool,width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 10).fill(Color.tangerine).frame(width: 26)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.navy, lineWidth: 2))
            .overlay(Capsule().fill(Color.navy).frame(width: 3, height: 20))
            .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("strip")).onChanged { drag in
                pause()
                let value = duration * (drag.location.x - (first ? 13 : 39)) / width
                let gap = min(0.25,duration)
                if adjustingSlow {
                    if first { cut.from = max(cut.start,min(cut.to-gap,value)) }
                    else { cut.to = min(cut.end,max(cut.from+gap,value)) }
                } else {
                    if first { cut.start = max(0,min(cut.end-gap,value)) }
                    else { cut.end = min(duration,max(cut.start+gap,value)) }
                    cut.from = max(cut.start,min(cut.from,cut.end-gap))
                    cut.to = min(cut.end,max(cut.to,cut.from+gap))
                }
            }.onEnded { _ in refreshTimeline() })
    }

    func pause() { playing = false; player.pause() }
    func playback() {
        guard !loading else { return }
        if playing { pause() } else { playing = true; player.play() }
    }
    func refreshTimeline() {
        if !plan.hasFace && (layout == .bubble || layout.split) { layout = .stats }
        resumePosition = .zero
        refresh()
    }
    func refresh() {
        pause()
        if resumePosition == nil && !loading { resumePosition = player.currentTime() }
        generation += 1
        loading = true
        failed = false
        problem = ""
    }

    private func loadPreview() async {
        let token = generation
        for attempt in 0...1 {
            do {
                if duration == 0 {
                    let asset = AVURLAsset(url:url)
                    guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw Failure("Missing video.") }
                    let length = try await video.load(.timeRange).duration.seconds
                    #if !targetEnvironment(simulator)
                    silent = try await asset.loadTracks(withMediaType:.audio).isEmpty
                    #endif
                    guard length.isFinite && length > 0 else { throw Failure("Clip could not be read.") }
                    guard !Task.isCancelled, generation == token else { return }
                    let endingURL = Ending.url(for: url)
                    let reaction: Ending?
                    if includeEnding && FileManager.default.fileExists(atPath: endingURL.path) {
                        reaction = try await Ending.load(endingURL)
                    } else { reaction = nil }
                    guard !Task.isCancelled, generation == token else { return }
                    ending = reaction
                    duration = length
                    cut = Cut(start:0,end:length,from:length*0.375,to:length*0.625)
                    if take.scope != nil && take.dual && take.frontEnd != 0 { layout = .bubble }
                    choosing = action == .save
                    #if DEBUG && targetEnvironment(simulator)
                    if CommandLine.arguments.contains("-saveAs") { choosing = true }
                    if CommandLine.arguments.contains("-cleanPreview") { layout = .clean }
                    #endif
                }
                let (source, composition) = try await plan.make(url)
                guard !Task.isCancelled, generation == token else { return }
                let item = AVPlayerItem(asset: source)
                item.videoComposition = composition
                item.audioTimePitchAlgorithm = .timeDomain
                player.replaceCurrentItem(with: item)
                // AVFoundation may report a decoding error after accepting the item.
                for _ in 0..<200 {
                    if item.status != .unknown { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard !Task.isCancelled, generation == token else { return }
                guard item.status == .readyToPlay else { throw Failure("Preview unavailable.") }
                if let position = resumePosition, position.isNumeric {
                    let last = max(.zero, source.duration - composition.frameDuration)
                    await player.seek(to: max(.zero, min(position, last)), toleranceBefore: .zero, toleranceAfter: .zero)
                    guard !Task.isCancelled, generation == token else { return }
                }
                resumePosition = nil
                loading = false
                if action == .play && token == 0 { playback() }
                return
            } catch {
                guard !Task.isCancelled, generation == token else { return }
                player.replaceCurrentItem(with: nil)
                if attempt == 0 {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled, generation == token else { return }
                } else {
                    loading = false
                    endingFailed = includeEnding && (ending != nil || FileManager.default.fileExists(atPath: Ending.url(for: url).path))
                    failed = true
                }
            }
        }
    }
    func save(omitEnding: Bool = false) {
        guard !busy else { return }
        var export = plan
        if omitEnding { export.ending = nil }
        busy = true
        Task {
            defer { busy = false }
            do {
                shared = try await export.save(url)
                player.replaceCurrentItem(with:nil)
                showingShare = true
            } catch {
                problem = error.localizedDescription
                saveFailed = true
            }
        }
    }
}

private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        let layer = view.layer as? AVPlayerLayer
        layer?.videoGravity = .resizeAspect
        layer?.player = player
    }
}
