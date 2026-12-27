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
    @State var options: Options
    let endingMissing: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @State private var editing = false
    @State private var autoSaveStarted = false
    @State private var showTarget = true
    let done: () -> Void
    @State private var player = AVPlayer()
    @State private var duration = 0.0
    @State private var cut = Cut()
    @State private var bubbleLeft = false
    @State private var layout = Layout.stats
    @State private var busy = false
    @State private var playing = false
    @State private var showingLayout = false
    @State private var adjustingSlow = false
    @State private var problem = ""
    @State private var silent = false
    @State private var shared: URL?
    @State private var showingShare = false
    @State private var savedVersion: Edits?
    @State private var sharedVersion: Edits?
    @State private var sharing = false
    private var saved: Bool { edits == savedVersion }
    @State private var missingCopy = false
    @State private var photosDenied = false

    private struct Edits: Equatable {
        let cut: Cut
        let layout: Layout
        let options: Options
        let wide, fill: Bool?
        let full, left, ending, showTarget: Bool
    }
    private var edits: Edits {
        Edits(cut: cut, layout: layout, options: options, wide: wideOverride,
              fill: fillOverride, full: full, left: bubbleLeft, ending: includeEnding, showTarget: showTarget)
    }
    @State private var baseline: Edits?
    private var changed: Bool { baseline.map { $0 != edits } ?? false }
    @State private var expires: Date?
    private var expired: Bool { expires.map { $0 <= Date() } ?? false }
    private var leaveMessage: String {
        if expired { return "This original has expired and will be removed when you leave." }
        return "The original stays in Recent clips until it expires."
    }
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
        var editedTake = take
        if !showTarget { editedTake.targetName = nil }
        return Plan(take: editedTake, options: options, layout: layout, cut: cut, wideOverride: wideOverride,
             full: full, ending: includeEnding ? ending : nil, bubbleLeft: bubbleLeft, fillOverride: fillOverride,
             handheldCrosshair: take.scope == nil && options.decoration)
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
                    if typeSize.isAccessibilitySize || editing || take.stopNotice != nil || silent || endingMissing {
                        GeometryReader { geo in
                            ScrollView {
                                reviewContent(previewHeight: max(175, geo.size.height * (editing ? 0.30 : 0.42))).frame(minHeight: geo.size.height)
                            }.background(SplashBackdrop())
                        }
                    } else {
                        reviewContent()
                    }
                }
            }
        }
        .alert("Discard edits? " + leaveMessage, isPresented: $confirmDiscard) {
            Button("Cancel", role: .cancel) {}
            Button("Leave review", role: .destructive) { done() }
        }
        .confirmationDialog((changed ? "Discard edits? " : "Leave review? ") + leaveMessage,isPresented:$confirmLeave,titleVisibility:.visible) {
            Button("Leave review",role:.destructive) { pause(); player.replaceCurrentItem(with:nil); done() }
        }
        .alert(sharing ? "Couldn’t share the clip" : "Couldn’t save the clip", isPresented: $saveFailed) {
            if photosDenied {
                Button("Open Settings") {
                    if let settings = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(settings)
                    }
                }
            }
            Button("Retry") { save(shareOnly: sharing) }
            if !photosDenied && includeEnding && ending != nil {
                Button(sharing ? "Share without ending" : "Save without ending") { save(omitEnding: true, shareOnly: sharing) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text(problem) }
        .disabled(busy)
        .overlay {
            if busy {
                ProgressView(sharing ? "Preparing to share…" : "Saving to Photos…")
                    .tint(.navy).foregroundStyle(Color.navy).padding(24).cardSurface()
            }
        }
        .sheet(isPresented:$showingShare) { if let shared { Share(url:shared) } }
        .sheet(isPresented:$editInk,onDismiss:{ refresh() }) { InkEditor(ink: $options.ink, enabled: $options.decoration) }
        .onChange(of: busy && phase == .active) { _, awake in
            UIApplication.shared.isIdleTimerDisabled = awake
        }
        .task(id: generation) { await loadPreview() }
        .onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemDidPlayToEndTime)) { event in
            if let item = event.object as? AVPlayerItem, item === player.currentItem {
                pause(); player.seek(to:.zero)
            }
        }
        .onAppear {
            if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                expires = date.addingTimeInterval(RecentClips.lifetime)
            }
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
            if busy { UIApplication.shared.isIdleTimerDisabled = false }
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
                if !playing && viewingTurn != 0 && editing {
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
                .padding(safe).padding(14)
            }
            .overlay(alignment: .bottomLeading) {
                if let message = take.stopNotice ?? (endingMissing ? "Selfie ending unavailable" : nil) {
                    Text(message).frame(maxWidth: 220).font(.brandDetail)
                        .foregroundStyle(.white).padding(8).background(.black.opacity(0.8), in: Capsule())
                        .padding(safe).padding(14)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if viewingTurn != 0 {
                    VStack(spacing: 4) {
                        Button(editing ? "Return to edits" : "Edit") {
                            pause()
                            expanded = false
                            viewingTurn = 0
                            editing = true
                        }.buttonStyle(SplashButton(fill: .cream, compact: true))
                        exportActions(compact: true)
                        Button("Done", action: leave).buttonStyle(SplashButton(fill: .cream, compact: true))
                    }.disabled(loading || duration == 0).padding(safe).padding(14)
                }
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

    private func reviewContent(previewHeight: CGFloat? = nil) -> some View {
        VStack(spacing: 10) {
            HStack {
                BrandTitle(text: editing ? "Edit clip" : "Preview").dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                Spacer()
                Text(String(format: "%.1f s", cut.duration + endingLength))
                    .font(.headlineBrand(17)).monospacedDigit()
                    .padding(.horizontal, 14).frame(minHeight: 34)
                    .sticker(Capsule(), fill: .sky, depth: 2, line: 2)
            }.padding(.horizontal, 20).padding(.top, 6)
            if editing { framing }
            previewSurface
                .frame(height: previewHeight)
                .frame(maxWidth: .infinity, maxHeight: previewHeight ?? .infinity)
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
            if endingMissing { Text("Selfie ending unavailable. Your main clip is safe.").font(.brandDetail).foregroundStyle(Color.warning) }
            if let notice = take.stopNotice {
                Text(notice).font(.body).foregroundStyle(Color.warning).padding(.horizontal)
            }
            if silent { Text("This clip has no audio.").font(.brandDetail).foregroundStyle(Color.warning) }
            VStack(spacing: 8) {
                if editing {
                    Picker("Editing tools", selection: $showingLayout) {
                        Text("Timing").tag(false)
                        Text("Layout").tag(true)
                    }.pickerStyle(.segmented)
                    if showingLayout {
                        if ending != nil {
                            Toggle("Include my ending", isOn: $includeEnding)
                                .tint(.sky).onChange(of: includeEnding) { _, _ in refresh() }
                        }
                        layouts
                        if let name = take.targetName, !name.isEmpty {
                            Toggle("Target name · \(name)", isOn: $showTarget)
                                .onChange(of: showTarget) { _, _ in refresh() }
                        }
                    } else { trim }
                    Button("Back to preview") { pause(); editing = false }
                        .buttonStyle(SplashButton())
                } else {
                    HStack {
                        Button { pause(); editing = true } label: {
                            Label("Edit", systemImage: "slider.horizontal.3")
                        }.disabled(loading || duration == 0)
                        Spacer()
                        Button("Done", action: leave)
                    }.buttonStyle(SplashButton(fill: .cream, compact: true))
                    exportActions(compact: false)
                }
            }.padding(14).cardSurface().padding(.horizontal, 16).padding(.vertical, 6)
        }
        .font(.brandLabel).foregroundStyle(Color.navy)
        .background(SplashBackdrop()).tint(.navy)
    }

    @ViewBuilder private var framing: some View {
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
    }

    private func leave() {
        pause()
        if changed || expired { confirmLeave = true }
        else { player.replaceCurrentItem(with: nil); done() }
    }

    @ViewBuilder private func exportActions(compact: Bool) -> some View {
        if saved && missingCopy {
            Text("The extra landscape copy couldn’t be saved.")
                .font(.brandDetail).foregroundStyle(Color.navy).padding(6).background(Color.cream, in: RoundedRectangle(cornerRadius: 8))
        } else if !saved && take.turn != 0 && !compact {
            Text("Also saves a plain landscape copy.").font(.brandDetail)
        }
        if saved {
            HStack(spacing: 6) {
                Text("Saved")
                Image(systemName: "checkmark.circle.fill")
            }
            .font(.headlineBrand(compact ? 15 : 18)).foregroundStyle(Color.navy)
            .padding(.horizontal, 16).frame(maxWidth: compact ? nil : .infinity, minHeight: 46)
            .sticker(Capsule(), fill: .sky)
            .accessibilityElement(children: .ignore).accessibilityLabel("Saved to Photos")
        } else {
            Button { save() } label: {
                Label("Save to Photos", systemImage: "photo.on.rectangle")
                    .frame(maxWidth: compact ? nil : .infinity)
            }.buttonStyle(SplashButton(compact: compact))
                .disabled(loading || duration == 0)
        }
        Button { save(shareOnly: true) } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }.buttonStyle(SplashButton(fill: .cream, compact: true))
            .disabled(loading || duration == 0)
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
        if choice == .clean { return "No stats" }
        guard take.dual else { return choice.rawValue }
        switch choice {
        case .stats: return "Stats"
        case .reaction: return take.scope != nil ? Face.split.rawValue : "Reaction"
        default: return choice.rawValue.capitalized
        }
    }

    var layouts: some View {
        VStack(spacing:6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize >= .xxLarge ? 1 : 2), spacing: 8) {
                ForEach(Layout.allCases.filter { $0 != .original && (plan.hasFace || ($0 != .reaction && $0 != .bubble)) }, id: \.self) { choice in
                    Button {
                        layout = choice
                        refresh()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: layoutSymbol(choice)).font(.system(size: 18)).frame(width: 24).accessibilityHidden(true)
                            Text(layoutTitle(choice)).font(.headlineBrand(17)).fixedSize(horizontal: false, vertical: true)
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
            let row = typeSize >= .xxLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 8))
            row {
                Toggle("Crosshair in clip", isOn: $options.decoration)
                    .tint(.sky).onChange(of: options.decoration) { _, _ in refresh() }
                HStack(spacing: 0) {
                    if take.scope != nil {
                        Button { pause(); editInk = true } label: {
                            Image(systemName: "paintbrush").frame(width: 44, height: 44)
                        }.accessibilityLabel("Edit crosshair")
                    }
                    Menu {
                        Toggle("Date and time", isOn: $options.showTimestamp)
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }.accessibilityLabel("More clip options")
                }
            }
            .onChange(of: options.showTimestamp) { _, _ in refresh() }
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
                    layout = take.initialLayout
                    // Handheld starts clean even when the user enables crosshairs for Scope.
                    if take.scope == nil { options.decoration = false }
                    baseline = edits
                    editing = action == .edit
                    #if DEBUG && targetEnvironment(simulator)
                    if CommandLine.arguments.contains("-saveAs") { editing = true; showingLayout = true }
                    if CommandLine.arguments.contains("-crosshair") { options.decoration = true }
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
                if action == .save && !autoSaveStarted {
                    autoSaveStarted = true
                    save()
                }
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
    func save(omitEnding: Bool = false, shareOnly: Bool = false) {
        guard !busy else { return }
        pause()
        sharing = shareOnly
        if shareOnly && !omitEnding && sharedVersion == edits, let shared,
           FileManager.default.fileExists(atPath: shared.path) {
            showingShare = true
            return
        }
        var export = plan
        if omitEnding { export.ending = nil }
        busy = true
        photosDenied = false
        let savedEdits = edits
        Task {
            defer { busy = false }
            do {
                let file: URL
                if shareOnly {
                    file = try await export.export(url)
                } else {
                    let result = try await export.save(url)
                    file = result.file
                    missingCopy = result.missingLandscapeCopy
                }
                if let shared { try? FileManager.default.removeItem(at: shared) }
                shared = file
                if omitEnding {
                    includeEnding = false
                    refresh()
                }
                sharedVersion = omitEnding ? edits : savedEdits
                if shareOnly {
                    showingShare = true
                } else {
                    baseline = sharedVersion
                    savedVersion = sharedVersion
                }
            } catch Plan.SaveError.photosDenied {
                photosDenied = true
                problem = "Allow Splashy Cam to add videos in Settings, then retry."
                saveFailed = true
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
