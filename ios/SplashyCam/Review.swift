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
    @ObservedObject var model: CameraModel
    @State private var enteredTarget: String?
    @State private var targetDraft = ""
    @State private var askingTarget = false
    private var target: String {
        (enteredTarget ?? take.targetName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let endingMissing: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editing = false
    @State private var autoSaveStarted = false
    let done: () -> Void
    @State private var player = AVPlayer()
    @State private var displayedSurface: UUID?
    @State private var surfaceID = UUID()
    private var waitingForFrame: Bool { loading || displayedSurface == nil }

    private var videoSurface: some View {
        let current = surfaceID
        return PlayerSurface(player: player) { id, ready in
            guard surfaceID == current else { return }
            if ready { displayedSurface = id }
            else if displayedSurface == id { displayedSurface = nil }
        }.id(current)
    }
    @State private var duration = 0.0
    @State private var cut = Cut()
    @State private var layout = Layout.stats
    @State private var busy = false
    @State private var playing = false
    @State private var showingLayout = false
    @State private var problem = ""
    @State private var silent = false
    @State private var shared: URL?
    @State private var showingShare = false
    @State private var savedVersion: Edits?
    @State private var sharedVersion: Edits?
    @State private var sharing = false
    @State private var initialEdits: Edits?
    private var interruptedOriginal: Bool { take.interrupted == true && edits == initialEdits }
    private var saved: Bool {
        edits == savedVersion || (interruptedOriginal && model.recent.first { $0.url == url }?.status == "saved")
    }
    @State private var retryingCopy = false
    @State private var copyFailed = false
    @State private var missingCopy = false
    @State private var photosDenied = false

    private struct Edits: Equatable {
        let target: String
        let cut: Cut
        let layout: Layout
        let options: Options
        let wide: Bool?
        let full, ending: Bool
    }
    private var edits: Edits {
        Edits(target: target, cut: cut, layout: layout, options: options, wide: wideOverride,
              full: full, ending: includeEnding)
    }
    @AppStorage(Options.advancedKey) private var advanced = false
    @State private var lastFrontLayout = Face.bubble

    @State private var editInk = false
    @State private var loading = true
    @State private var failed = false
    @State private var generation = 0
    @State private var wideOverride: Bool?
    @State private var resumePosition: CMTime?
    @State private var thumbnail: UIImage?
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
        editedTake.targetName = !target.isEmpty ? target : nil
        return Plan(take: editedTake, options: options, layout: layout, cut: cut, wideOverride: wideOverride,
             full: full, ending: includeEnding ? ending : nil,
             handheldCrosshair: take.scope == nil && options.decoration)
    }

    private var orientationBlocked: Bool {
        phase != .active || busy || editInk || showingShare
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
                    exitButton.buttonStyle(SplashButton(fill: .white))
                }
            } else {
                if expanded {
                    largePreview
                } else if viewingTurn != 0 {
                    sidewaysReview
                } else {
                    reviewScreen
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: editing)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: expanded)
        .sensoryFeedback(.selection, trigger: editing)
        .sensoryFeedback(.selection, trigger: showingLayout)
        .sensoryFeedback(.selection, trigger: cut.speed)
        .sensoryFeedback(.selection, trigger: layout)
        .alert("Target name", isPresented: $askingTarget) {
            TextField("Target name", text: $targetDraft)
            Button("Save") {
                let name = targetDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                enteredTarget = name
                refresh()
                save()
            }.disabled(targetDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Save without a name") { save(skipTarget: true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your host requested a name. It will appear only on this export. Set a default in Mods for future clips.") }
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
        .alert("Clean copy not saved", isPresented: $copyFailed) {
            Button("Retry clean copy", action: retryCleanCopy)
            Button("Cancel", role: .cancel) {}
        } message: { Text(problem) }
        .disabled(busy)
        .overlay {
            if busy {
                ProgressView(retryingCopy ? "Saving clean copy…" : sharing ? "Preparing to share…" : "Saving to Photos…")
                    .tint(.navy).foregroundStyle(Color.navy).padding(24).cardSurface()
            }
        }
        .sheet(isPresented:$showingShare) { if let shared { Share(url:shared) } }
        .sheet(isPresented:$editInk,onDismiss:{ refresh() }) { CameraEditor(ink: $options.ink, enabled: $options.decoration, turn: viewingTurn) }
        .onChange(of: orientationBlocked) { _, blocked in
            if !blocked { followPhone() }
        }
        .onChange(of: busy && phase == .active) { _, awake in
            UIApplication.shared.isIdleTimerDisabled = awake
        }
        .task(id: generation) { await loadPreview() }
        .task(id: waitingForFrame) {
            guard waitingForFrame else { return }
            // A ready player item can still fail to deliver a displayable frame.
            while loading && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled && waitingForFrame && !failed && !loading && phase == .active {
                pause()
                failed = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemDidPlayToEndTime)) { event in
            if let item = event.object as? AVPlayerItem, item === player.currentItem {
                pause(); player.seek(to:.zero)
            }
        }
        .onAppear {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            followPhone()
            #if DEBUG && targetEnvironment(simulator)
            if CommandLine.arguments.contains("-fullReview") { viewingTurn = take.turn; expanded = true }
            if CommandLine.arguments.contains("-sideReview") { viewingTurn = take.turn }
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            if !orientationBlocked { followPhone() }
        }
        .onDisappear {
            if busy { UIApplication.shared.isIdleTimerDisabled = false }
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
            pause()
        }
    }

    private var largePreview: some View {
        CameraCanvas(turn: viewingTurn) { safe in
            ZStack {
                SplashBackdrop()
                videoSurface.aspectRatio(plan.size, contentMode: .fit)
                if waitingForFrame { ProgressView().tint(.navy).toolBubble() }
                else if !playing {
                    Image(systemName: "play.fill").toolBubble(.tangerine)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(safe).padding(14)
                }
            }
            .contentShape(Rectangle()).onTapGesture { if !waitingForFrame { playback() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(waitingForFrame ? "Loading preview" : playing ? "Pause" : "Play selection")
            .accessibilityAddTraits(.isButton).accessibilityAction { if !waitingForFrame { playback() } }
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                if drag.translation.height > max(54, abs(drag.translation.width) * 1.5) {
                    expanded = false
                }
            })
            .overlay(alignment: .top) {
                if !playing && viewingTurn != 0 && editing && showingLayout {
                    formatPicker.frame(width: 260).padding(safe).padding(14)
                }
            }
            .overlay(alignment: .topLeading) {
                Button {
                    expanded = false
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
        }
    }

    private var sidewaysReview: some View {
        CameraCanvas(turn: viewingTurn) { safe in
            HStack(spacing: 14) {
                preview
                Group {
                    if editing {
                        editorPanel
                    } else {
                        GeometryReader { bounds in
                            ScrollView {
                                VStack(spacing: 12) {
                                    header
                                    notices.padding(.horizontal, 14)
                                    footer
                                }
                                .padding(.vertical, 6)
                                .frame(minHeight: bounds.size.height, alignment: .center)
                            }.scrollBounceBehavior(.basedOnSize)
                        }
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .frame(width: editing ? 346 : 300)
            }
            .padding(safe).padding(.horizontal, 12).padding(.vertical, 14)
            .font(.brandLabel).foregroundStyle(Color.navy)
            .background(SplashBackdrop()).tint(.navy)
        }
    }

    private var exitTitle: String { action == nil ? "start over" : "back" }

    private func leave() {
        pause()
        player.replaceCurrentItem(with: nil)
        done()
    }

    private var reviewScreen: some View {
        VStack(spacing: 14) {
            if editing {
                GeometryReader { geo in
                    VStack(spacing: 14) {
                        preview
                        // Keep the tabs and preview still when optional tools appear.
                        editorPanel
                            .frame(height: min(432, geo.size.height * 0.59))
                            .layoutPriority(1)
                    }
                }.padding(.horizontal, 16)
            } else {
                header
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing: 10) {
                            let extraCopy: CGFloat = options.saveCleanCopy && !saved ? 48 : 0
                            preview.frame(height: max(150, geo.size.height - 10 - extraCopy))
                            notices
                        }.padding(.horizontal, 16).padding(.vertical, 5)
                    }.scrollBounceBehavior(.basedOnSize)
                }
                footer
            }
        }
        .padding(.vertical, 10)
        .font(.brandLabel).foregroundStyle(Color.navy)
        .background(SplashBackdrop()).tint(.navy)
    }

    private var editorPanel: some View {
        VStack(spacing: 7) {
            if advanced { header }
            else {
                Button("more in advanced") { advanced = true }
                    .font(.brandLabel).frame(minHeight: 44)
            }
            ScrollView { editorContents }
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .id(showingLayout)
                .transition(reduceMotion ? .opacity : .move(edge: showingLayout ? .trailing : .leading))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: showingLayout)
            Divider()
            footer
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .cardSurface()
    }

    private var editorContents: some View {
        VStack(spacing: 10) {
            notices
            if !advanced {
                formatPicker
                trim
                layouts
            } else if showingLayout { layouts } else {
                trim
            }
        }
        .padding(.trailing, 3).padding(.vertical, 4)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if editing {
                SplashSegments("Edit", selection: $showingLayout, [(false, "timing"), (true, "clip options")])
                    .onPageSwipe { showingLayout = $0 }
            } else {
                BrandTitle(text: "got it.", size: viewingTurn != 0 ? 30 : 36)
                Spacer()
                Text(String(format: "%.1f s", cut.duration + endingLength))
                    .font(.headlineBrand(17)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 10).frame(minHeight: 34)
                    .sticker(Capsule(), fill: .sky, depth: 2, line: 2)
            }
            Button { expanded = true } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right").toolBubble(.white)
            }.accessibilityLabel("Full screen")
            shareButton
        }.dynamicTypeSize(...DynamicTypeSize.xxxLarge).padding(.horizontal, editing ? 0 : 18)
    }

    private var shareButton: some View {
        Button { save(shareOnly: true) } label: {
            Image(systemName: "square.and.arrow.up").toolBubble(.white)
        }.accessibilityLabel("Share").disabled(loading || duration == 0)
    }

    private var preview: some View {
        videoSurface
            .aspectRatio(plan.size, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .sticker(RoundedRectangle(cornerRadius: 14), fill: .cream, depth: 2, line: 2)
            .overlay {
                if waitingForFrame { ProgressView().tint(.navy).toolBubble() }
                else if !playing { Image(systemName: "play.fill").toolBubble(.tangerine) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle()).onTapGesture { if !waitingForFrame { playback() } }
            .onPageSwipe { forward in
                guard !busy, !loading, duration > 0 else { return }
                if !editing {
                    if forward { beginEditing() }
                } else if advanced && showingLayout != forward {
                    showingLayout = forward
                } else if !forward {
                    pause()
                    editing = false
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(waitingForFrame ? "Loading preview" : playing ? "Pause" : "Play selection")
            .accessibilityAddTraits(.isButton).accessibilityAction { if !waitingForFrame { playback() } }
    }

    @ViewBuilder private var notices: some View {
        Group {
            if endingMissing { Text("Selfie ending unavailable. Your main clip is safe.") }
            if let message = model.deliveryMessages[url] { Text(message) }
            if let notice = take.stopNotice { Text(notice) }
            if silent { Text("This clip has no audio.") }
        }.font(.brandDetail).foregroundStyle(Color.warning)
        if !saved && options.saveCleanCopy { Text("Also saves a clean rear-camera copy.").font(.brandDetail) }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if saved && missingCopy {
                Text("Main video saved. Clean copy failed.")
                    .font(.brandDetail).foregroundStyle(Color.warning).multilineTextAlignment(.center)
            }
            if !advanced && !editing { formatPicker }
            if editing {
                HStack(spacing: 12) {
                    Button { pause(); editing = false } label: {
                        Label("back", systemImage: "chevron.left").frame(maxWidth: .infinity, minHeight: 50)
                    }.buttonStyle(SplashButton(fill: .white))
                    saveButton
                }
            } else {
                saveButton
                let row = typeSize >= .xxLarge || viewingTurn != 0 ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
                row {
                    exitButton
                    editButton
                }.buttonStyle(SplashButton(fill: .white))
                Text("every clip stays in recent clips for 48 hours.")
                    .font(.brandDetail).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.dynamicTypeSize(...DynamicTypeSize.xxxLarge).padding(.horizontal, editing ? 0 : 18)
    }

    private var exitButton: some View {
        Button(action: leave) {
            Label(exitTitle, systemImage: action == nil ? "arrow.counterclockwise" : "chevron.left")
                .frame(maxWidth: .infinity)
        }.accessibilityHint(action == nil ? "Return to the camera without saving to Photos" : "Return to Recent clips")
    }

    private func beginEditing() {
        pause()
        expanded = false
        showingLayout = false
        editing = true
    }

    private var editButton: some View {
        Button(action: beginEditing) {
            Label("edit", systemImage: "slider.horizontal.3")
                .frame(maxWidth: .infinity)
        }.disabled(loading || duration == 0)
    }

    @ViewBuilder private var saveButton: some View {
        if saved && missingCopy {
            Button(action: retryCleanCopy) {
                Text("Retry clean copy").frame(maxWidth: .infinity, minHeight: 50)
            }.buttonStyle(SplashButton())
        } else {
            primarySaveButton
        }
    }

    private var primarySaveButton: some View {
        Button { save() } label: {
            Label(saved ? "saved" : "save", systemImage: saved ? "checkmark.circle.fill" : "square.and.arrow.down")
                .font(.headlineBrand(editing ? 20 : 22)).frame(maxWidth: .infinity, minHeight: editing ? 50 : 54)
        }.buttonStyle(SplashButton(fill: saved ? .sky : .tangerine))
            .accessibilityLabel(saved ? "Saved to Photos" : "Save to Photos")
            .disabled(saved || loading || duration == 0 || (interruptedOriginal && model.delivering.contains(url)))
    }

    @ViewBuilder
    private var formatPicker: some View {
        if take.turn != 0 { formatChoices }
    }

    private var formatChoices: some View {
        HStack(spacing: 10) {
            ForEach([false, true], id: \.self) { wide in
                let selected = plan.wide == wide
                Button {
                    guard !selected else { return }
                    wideOverride = wide
                    refresh()
                } label: {
                    VStack(spacing: 3) {
                        Group {
                            if let thumbnail {
                                let picture = Image(uiImage: thumbnail).resizable()
                                if plan.scoped && wide == (take.turn != 0) {
                                    picture.scaledToFill()
                                } else {
                                    picture.scaledToFit()
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .background { picture.scaledToFill().blur(radius: 3).brightness(-0.15) }
                                }
                            } else {
                                LayoutPicture(choice: .clean, wide: wide, compact: true)
                            }
                        }
                        .frame(width: wide ? 57 : 18, height: 32).clipped()
                        .overlay(Rectangle().strokeBorder(Color.navy, lineWidth: 1))
                        Text(wide ? "landscape" : "vertical").font(.headlineBrand(16))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
                    .overlay(alignment: .topTrailing) {
                        if selected { Image(systemName: "checkmark.circle.fill").padding(5) }
                    }
                    .sticker(RoundedRectangle(cornerRadius: 14), fill: selected ? .sky : .white, depth: 2, line: 2)
                }.accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.task(id: url) {
            guard thumbnail == nil else { return }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.maximumSize = CGSize(width: 320, height: 320)
            guard let frame = try? await generator.image(at: .zero).image, !Task.isCancelled else { return }
            // Dual movies pack the rear and front side by side.
            let rect = CGRect(x: 0, y: 0, width: frame.width / (take.dual ? 2 : 1), height: frame.height)
            if let rear = frame.cropping(to: rect) {
                thumbnail = UIImage(cgImage: rear, scale: 1, orientation: take.turn == 0 ? .up : (take.turn > 0 ? .left : .right))
            }
        }
    }

    private var layouts: some View {
        VStack(spacing: 10) {
            framing
            ClipOptions(options: $options, target: Binding(
                get: { enteredTarget ?? take.targetName ?? "" },
                set: { enteredTarget = $0; refresh() }),
                front: plan.hasFace ? Binding(
                    get: { !layout.fullFramePreview },
                    set: { enabled in
                        layout = enabled ? (lastFrontLayout == .split ? .reaction : .bubble) : .stats
                        refresh()
                    }) : nil,
                layout: Binding(get: { layout.split ? .split : .bubble }, set: { choice in
                    lastFrontLayout = choice
                    layout = choice == .split ? .reaction : .bubble
                    refresh()
                }),
                ending: ending == nil ? nil : Binding(get: { includeEnding }, set: {
                    includeEnding = $0
                    refresh()
                }),
                host: model.host, advanced: advanced, editing: true, scoped: take.scope != nil)
            if advanced {
                if take.scope != nil {
                    Button { pause(); editInk = true } label: {
                        Label("Edit crosshair", systemImage: "paintbrush").frame(minHeight: 44)
                    }
                }
                if layout.usesStats { DisplayOptions(options: $options) }
            }
        }
        .padding(.horizontal, 10).background(Color.cream, in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: options) { _, _ in if !editInk { refresh() } }
    }

    private var framing: some View {
        let compact = viewingTurn != 0
        return VStack(spacing: 10) {
            let choices: [Layout] = plan.hasFace ? [.clean, .stats, .bubble, .reaction] : [.clean, .stats]
            let columns = typeSize >= .xxLarge ? 2 : choices.count
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns), spacing: 10) {
                ForEach(choices, id: \.self) { choice in
                    Button {
                        guard layout != choice else { return }
                        if !choice.fullFramePreview { lastFrontLayout = choice.split ? .split : .bubble }
                        layout = choice
                        refresh()
                    } label: {
                        VStack(spacing: 4) {
                            LayoutPicture(choice: choice, wide: plan.wide, compact: compact)
                            Text(choice.split ? "split" : choice.rawValue)
                                .font(.headlineBrand(16)).lineLimit(1).minimumScaleFactor(0.7)
                        }.padding(compact ? 4 : 6).frame(maxWidth: .infinity)
                            .sticker(RoundedRectangle(cornerRadius: 14),
                                     fill: layout == choice ? .sky : .white, depth: 2, line: 2)
                    }.accessibilityAddTraits(layout == choice ? .isSelected : [])
                }
            }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .onPageSwipe { if advanced && !$0 { showingLayout = false } }
            if advanced { formatPicker }
            if take.scope != nil {
                SplashSegments("Framing", selection: $full, [(false, "scope"), (true, "full")])
                    .onChange(of: full) { _, _ in refresh() }
            }
        }
    }

    private var trim: some View {
        VStack(spacing: viewingTurn == 0 && typeSize < .xxLarge ? 12 : 7) {
            if advanced {
                let row = typeSize >= .xxLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 8))
                row {
                    Text("slow-mo").font(.headlineBrand(16)).fixedSize().dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    HStack(spacing: 6) {
                        speedButton("off", 1)
                        speedButton("half", 0.5)
                        speedButton("quarter", 0.25)
                    }
                }
            }
            times(cut.start, cut.end)
                .contentShape(Rectangle())
                .onPageSwipe { if advanced && $0 { showingLayout = true } }
            GeometryReader { geo in
                let width = max(1, geo.size.width - 88)
                let scale = width / max(duration, 0.001)
                let lo = cut.start * scale
                let hi = cut.end * scale
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 12).fill(Color.cream)
                    HStack(spacing: 0) {
                        ForEach(0..<41, id: \.self) { i in
                            Rectangle().fill(Color.navy.opacity(0.55))
                                .frame(width: 1, height: i % 5 == 0 ? 22 : 10).frame(maxWidth: .infinity)
                        }
                    }.padding(.horizontal, 44).frame(height: 46)
                    Rectangle().fill(Color.tangerine.opacity(0.25))
                        .frame(width: max(0, hi-lo), height: 46).offset(x: lo+44)
                    grip(.start, scale).offset(x: lo)
                    grip(.end, scale).offset(x: hi+44)
                    if cut.speed != 1 {
                        let span = max(0, (cut.to-cut.from)*scale)
                        HStack(spacing: 0) {
                            grip(.from, scale)
                            Color.sky.frame(width: span, height: 46)
                                .overlay { if span > 24 { Image(systemName: "arrow.left.and.right").font(.system(size: 16, weight: .bold)) } }
                                .contentShape(Rectangle())
                                .gesture(drag(.move, scale))
                            grip(.to, scale)
                        }
                        .background(Color.sky, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.navy, lineWidth: 2).allowsHitTesting(false))
                        .offset(x: cut.from*scale, y: 46)
                    }
                }
            }.coordinateSpace(name: "timeline").frame(height: cut.speed == 1 ? 46 : 92)
            if advanced {
                if cut.speed != 1 {
                    GeometryReader { geo in
                        let scale = max(1, geo.size.width - 88) / max(duration, 0.001)
                        times(cut.from, cut.to).foregroundStyle(Color.blue)
                            .frame(maxHeight: .infinity)
                            .overlay {
                                if (cut.to - cut.from) * scale < 44 {
                                    Image(systemName: "arrow.left.and.right")
                                        .frame(width: 52, height: 44).background(Color.sky, in: Capsule())
                                        .contentShape(Rectangle()).gesture(drag(.move, scale))
                                        .accessibilityLabel("Move slow motion")
                                        .accessibilityAdjustableAction { direction in
                                            adjust(.move, cut, direction == .increment ? 0.1 : -0.1)
                                            refreshTimeline()
                                        }
                                }
                            }
                    }.coordinateSpace(name: "timeline").frame(height: 44)
                } else {
                    HStack {
                        Text(typeSize >= .xxLarge ? "Drag to trim" : "Drag the orange handles to trim.").font(.brandDetail)
                        Spacer(minLength: 4)
                        Text(String(format: "%.1f s", cut.duration + endingLength))
                            .font(.headlineBrand(16)).monospacedDigit().fixedSize()
                            .padding(.horizontal, 10).frame(minHeight: 30)
                            .background(Color.sky.opacity(0.2), in: Capsule())
                    }.padding(.top, 4)
                    .contentShape(Rectangle())
                    .onPageSwipe { if $0 { showingLayout = true } }
                }
            }
        }
    }

    private func times(_ start: Double, _ end: Double) -> some View {
        HStack {
            Text(String(format: "%.2fs", start))
            Spacer()
            Text(String(format: "%.2fs", end))
        }.font(.brandDetail.monospacedDigit()).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func speedButton(_ title: String, _ rate: Double) -> some View {
        Button {
            guard cut.speed != rate else { return }
            cut.speed = rate
            refreshTimeline()
        } label: {
            Text(title).font(.headlineBrand(15)).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 3).frame(maxWidth: .infinity, minHeight: 44)
                .sticker(RoundedRectangle(cornerRadius: 12), fill: cut.speed == rate ? .sky : .white, depth: 2, line: 2)
        }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityAddTraits(cut.speed == rate ? .isSelected : [])
    }

    private enum RangePart: String { case start, end, from = "slow-mo start", to = "slow-mo end", move }
    @State private var dragOrigin: Cut?

    private func timeForGrip(_ part: RangePart) -> Double {
        switch part {
        case .start: cut.start
        case .end: cut.end
        case .from, .move: cut.from
        case .to: cut.to
        }
    }

    private func grip(_ part: RangePart, _ scale: CGFloat) -> some View {
        let trim = part == .start || part == .end
        return RoundedRectangle(cornerRadius: 10).fill(trim ? Color.tangerine : Color.sky)
            .frame(width: 26, height: 46)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(trim ? Color.navy : .clear, lineWidth: 2))
            .overlay(Capsule().fill(Color.navy).frame(width: 3, height: 20))
            .frame(width: 44, height: 46)
            .contentShape(Rectangle())
            .gesture(drag(part, scale))
            .accessibilityLabel(part.rawValue)
            .accessibilityValue(String(format: "%.2f seconds", timeForGrip(part)))
            .accessibilityAdjustableAction { direction in
                adjust(part, cut, direction == .increment ? 0.1 : -0.1)
                refreshTimeline()
            }
    }

    private func drag(_ part: RangePart, _ scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("timeline")).onChanged { event in
            pause()
            let origin = dragOrigin ?? cut
            dragOrigin = origin
            adjust(part, origin, event.translation.width / scale)
        }.onEnded { _ in
            dragOrigin = nil
            refreshTimeline()
        }
    }

    private func adjust(_ part: RangePart, _ origin: Cut, _ delta: Double) {
        let gap = min(0.25, duration)
        var next = origin
        switch part {
        case .start: next.start = max(0, min(origin.end-gap, origin.start+delta))
        case .end: next.end = min(duration, max(origin.start+gap, origin.end+delta))
        case .from: next.from = max(origin.start, min(origin.to-gap, origin.from+delta))
        case .to: next.to = min(origin.end, max(origin.from+gap, origin.to+delta))
        case .move:
            let shift = max(origin.start-origin.from, min(origin.end-origin.to, delta))
            next.from += shift
            next.to += shift
        }
        if part == .start || part == .end {
            let span = min(max(gap, origin.to-origin.from), next.end-next.start)
            next.from = max(next.start, min(origin.from, next.end-span))
            next.to = min(next.end, next.from+span)
        }
        cut = next
    }

    func pause() { playing = false; player.pause() }
    func playback() {
        guard !loading else { return }
        if playing { pause() } else { playing = true; player.play() }
    }
    func refreshTimeline() {
        if !plan.hasFace && (layout == .bubble || layout.split) { layout = .clean }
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
                    let halfSpan = min(length / 2, max(0.125, length / 8))
                    cut = Cut(start: 0, end: length, from: length / 2 - halfSpan, to: length / 2 + halfSpan)
                    wideOverride = options.exportWide
                    full = take.initialFull
                    layout = take.initialLayout
                    lastFrontLayout = layout.split ? .split : .bubble
                    initialEdits = edits
                    editing = action == .edit
                    #if DEBUG && targetEnvironment(simulator)
                    if CommandLine.arguments.contains("-timing") { editing = true }
                    if CommandLine.arguments.contains("-slow") && advanced { cut.speed = 0.5 }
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
                displayedSurface = nil
                player.replaceCurrentItem(with: item)
                surfaceID = UUID()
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
                #if DEBUG && targetEnvironment(simulator)
                if CommandLine.arguments.contains("-compare") {
                    do { try await ReleaseChecks.export(plan, url: url, advanced: advanced) }
                    catch { ReleaseChecks.result("FAIL \(error)") }
                }
                #endif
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
    private func retryCleanCopy() {
        guard saved, missingCopy, !busy else { return }
        let export = plan
        pause()
        busy = true
        retryingCopy = true
        Task {
            defer { retryingCopy = false; busy = false }
            do {
                try await export.retryCleanCopy(url)
                missingCopy = false
            } catch Plan.SaveError.photosDenied {
                problem = "The main video is saved. Allow Photos access in Settings and retry the clean copy."
                copyFailed = true
            } catch {
                problem = error.localizedDescription
                copyFailed = true
            }
        }
    }

    func save(omitEnding: Bool = false, shareOnly: Bool = false, skipTarget: Bool = false) {
        guard !busy else { return }
        pause()
        if !shareOnly && interruptedOriginal, let item = model.recent.first(where: { $0.url == url }) {
            Task { await model.deliver(item) }
            return
        }
        if !shareOnly && !skipTarget && options.askForTarget == true && target.isEmpty {
            targetDraft = ""
            askingTarget = true
            return
        }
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
                    missingCopy = result.missingCleanCopy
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
                    savedVersion = sharedVersion
                    #if DEBUG && targetEnvironment(simulator)
                    if CommandLine.arguments.contains("-checkHostSave") {
                        let correct = export.wide && export.full && export.layout.split && export.options.look == .night
                            && export.options.decoration && !export.options.showTimestamp
                        ReleaseChecks.result(correct ? "PASS host quick save" : "FAIL host quick save")
                    }
                    #endif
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
    let visibility: (UUID, Bool) -> Void
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        let identity = UUID()
        var observation: NSKeyValueObservation?
        var visibility: ((UUID, Bool) -> Void)?
    }
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        guard let layer = view.layer as? AVPlayerLayer else { return }
        view.visibility = visibility
        guard view.observation == nil else { return }
        layer.videoGravity = .resizeAspect
        layer.player = player
        view.observation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak view] _, _ in
            DispatchQueue.main.async { [weak view] in
                guard let view, let layer = view.layer as? AVPlayerLayer else { return }
                view.visibility?(view.identity, layer.isReadyForDisplay)
            }
        }
    }
    static func dismantleUIView(_ view: Surface, coordinator: ()) {
        view.observation = nil
        let id = view.identity, update = view.visibility
        DispatchQueue.main.async { update?(id, false) }
        view.visibility = nil
        (view.layer as? AVPlayerLayer)?.player = nil
    }
}

private struct LayoutPicture: View {
    let choice: Layout
    let wide, compact: Bool

    var body: some View {
        let direction = wide ? AnyLayout(HStackLayout(spacing: 1)) : AnyLayout(VStackLayout(spacing: 1))
        direction {
            LinearGradient(colors: [.sky, .cream], startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .bottom) {
                    Image(systemName: "mountain.2.fill").resizable().foregroundStyle(Color.navy)
                        .frame(maxHeight: choice.split ? 10 : 20)
                }
            if choice.split {
                Color.cream.overlay { Image(systemName: "person.fill").font(.system(size: 13)) }
            }
        }
        .overlay(alignment: .topTrailing) {
            if choice == .bubble {
                Image(systemName: "person.circle.fill").font(.system(size: 18))
                    .background(.white, in: Circle()).padding(2)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if choice.usesStats {
                Text("00:07").font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white).padding(2).background(Color.navy)
            }
        }
        .frame(height: compact ? 32 : 42).clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
