import SwiftUI
import AVFoundation

struct ModsDrawer: View {
    @Binding var options: Options
    let turn: Int
    let safe: EdgeInsets
    let done: () -> Void
    @ObservedObject var model: CameraModel
    private enum Drag {
        case idle, scrolling, sliding(CGFloat)

        var distance: CGFloat {
            if case let .sliding(value) = self { return value }
            return 0
        }
    }

    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.25)))
    private var drag = Drag.idle
    @State private var closing = false

    var body: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width, 370 + safe.trailing)
            let offset = closing ? width : min(width, drag.distance)
            ZStack(alignment: .trailing) {
                Color.navy.opacity(0.62 * (1 - offset / max(width, 1)))
                    .onTapGesture(perform: done)
                Mods(options: $options, turn: turn, done: done, model: model)
                    .padding(.top, safe.top).padding(.bottom, safe.bottom)
                    .padding(.trailing, safe.trailing)
                    .frame(width: width)
                    .background(Color.cream)
                    .clipped()
                    .offset(x: offset)
                    .simultaneousGesture(swipe)
                    .transition(.move(edge: .trailing))
            }
            .coordinateSpace(name: "modsDrawer")
            .allowsHitTesting(!closing)
            .accessibilityAddTraits(.isModal)
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("modsDrawer"))
            .updating($drag) { event, state, _ in
                let delta = event.translation
                // Lock the direction so scrolling never turns into a dismissal.
                switch state {
                case .scrolling: break
                case .idle where delta.width <= abs(delta.height): state = .scrolling
                default: state = .sliding(max(0, delta.width))
                }
            }
            .onEnded { event in
                // GestureState can reset at lift-off. Use the final movement for dismissal.
                let delta = event.translation
                let projected = event.predictedEndTranslation.width
                guard delta.width > abs(delta.height),
                      delta.width >= 44 || (delta.width >= 14 && projected >= 72) else { return }
                withAnimation(.snappy(duration: 0.18)) {
                    closing = true
                } completion: {
                    done()
                }
            }
    }
}

struct Mods: View {
    @Binding var options: Options
    let turn: Int
    let done: () -> Void
    @ObservedObject var model: CameraModel
    @State private var editing = false
    @AppStorage(Options.advancedKey) private var advanced = false
    @AppStorage("lastFrontLayout") private var lastLayout = Face.bubble

    private var frontEnabled: Binding<Bool> {
        Binding(get: { options.face != .off }, set: { enabled in
            if enabled {
                options.face = lastLayout == .split ? .split : .bubble
            } else {
                lastLayout = options.face
                options.face = .off
            }
        })
    }

    private enum Page: String, CaseIterable {
        case camera = "Camera", aim = "Aim", display = "Display"
    }
    @State private var page = Page.camera
    @State private var showingHostCode = false

    var body: some View {
        VStack(spacing: turn == 0 ? 10 : 6) {
            HStack(spacing: 9) {
                BrandTitle(text: "mods", size: turn == 0 ? 36 : 30)
                Spacer(minLength: 0)
                Menu {
                    Picker("Controls", selection: $advanced) {
                        Text("Basic").tag(false)
                        Text("Advanced").tag(true)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(advanced ? "Advanced" : "Basic").font(.headlineBrand(16)).lineLimit(1).minimumScaleFactor(0.85)
                        Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
                    }.frame(minHeight: 44)
                }.accessibilityLabel("Control level").accessibilityValue(advanced ? "Advanced" : "Basic")
                Spacer(minLength: 0)
                Button("done", action: done).buttonStyle(SplashButton(compact: turn != 0))
            }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(.horizontal, 18).padding(.top, turn == 0 ? 10 : 8)

            HStack(spacing: 10) {
                ForEach([true, false], id: \.self) { scope in
                    let selected = options.scope == scope
                    Button {
                        if !scope && page == .aim { page = .camera }
                        options.sightEnabled = scope
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: scope ? "scope" : "iphone")
                            Text(scope ? "Scope" : "Handheld").font(.headlineBrand(17))
                            Spacer(minLength: 0)
                            if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.sky) }
                        }.padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: turn == 0 ? 56 : 44)
                            .foregroundStyle(selected ? Color.white : Color.navy)
                            .sticker(RoundedRectangle(cornerRadius: 14), fill: selected ? .navy : .white, depth: 2, line: 2)
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.horizontal, 16)
                .onChange(of: advanced) { _, _ in page = .camera }
            if advanced {
                HStack(spacing: 0) {
                    ForEach(Page.allCases.filter { options.scope || $0 != .aim }, id: \.self) { item in
                        Button { page = item } label: {
                            Text(item.rawValue).font(.headlineBrand(18))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .overlay(alignment: .bottom) {
                                    if page == item { Capsule().fill(Color.navy).frame(height: 4) }
                                }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(page == item ? .isSelected : [])
                    }
                }.background(alignment: .bottom) { Color.navy.opacity(0.2).frame(height: 1) }
                    .padding(.horizontal, 16)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: turn == 0 ? 18 : 10) {
                    switch advanced ? page : .camera {
                    case .camera:
                        commonSettings

                    case .aim: aiming
                    case .display: displaySettings
                    }
                    HelpFooter().frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }.scrollDismissesKeyboard(.interactively).id(advanced ? page.rawValue : "Basic")
        }
        .font(.brandLabel).foregroundStyle(Color.navy)
        .background(SplashBackdrop())
        .overlay(alignment: .leading) {
            Rectangle().fill(Color.navy).frame(width: 3).ignoresSafeArea()
        }
        .accessibilityAction(.escape) { done() }
        .onAppear {
            #if DEBUG && targetEnvironment(simulator)
            let args = CommandLine.arguments
            editing = args.contains("-editor")
            if args.contains("-aimMods") || editing { page = .aim }
            if args.contains("-displayMods") { page = .display }
            #endif
        }
        .sheet(isPresented: $showingHostCode) {
            HostRulesScreen(options: $options, model: model) { showingHostCode = false }
        }
        .tint(.navy).sheet(isPresented: $editing) {
            CameraEditor(ink: $options.ink, enabled: $options.decoration, turn: turn)
        }
    }

    @ViewBuilder private var commonSettings: some View {
        if advanced {
            note(options.scope
                 ? (turn == 0 ? "Side mount · Hold sideways for top." : "Top mount · Hold upright for side.")
                 : "Film full screen without a crosshair.")
            cameraSettings
        } else {
            activeExtras
        }
        group("Clip options") {
            setting("Date and time on clips", "calendar", $options.showTimestamp)
            hostNote(.date)
            rule
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    symbol("scope")
                    Text("Target name")
                }
                if model.host?[.target] == true {
                    Toggle("Ask when saving", isOn: Binding(get: { options.askForTarget == true },
                                                           set: { options.askForTarget = $0 })).tint(.sky)
                    hostNote(.target)
                }
                HStack {
                    TextField("Optional", text: Binding(get: { model.targetName }, set: model.updateTarget))
                        .accessibilityLabel("Target name")
                        .textInputAutocapitalization(.words).autocorrectionDisabled()
                        .submitLabel(.done)
                    if !model.targetName.isEmpty {
                        Button { model.updateTarget("") } label: {
                            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("Clear target name")
                    }
                }.padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Color.navy.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                if !model.targetError.isEmpty { note(model.targetError) }
            }.padding(.vertical, 12)
            rule
            setting("End on me", "person.crop.circle", $options.endOnMe,
                    "Record 3 seconds with the front camera and mic after you tap stop.")
            hostNote(.ending)
            rule
            setting("Also save a clean copy", "doc.on.doc", $options.saveCleanCopy)
            hostNote(.clean)
            if model.host?[.crosshair] == true {
                rule
                setting("Crosshair on the clip", "plus.viewfinder", $options.decoration)
                hostNote(.crosshair)
            }
            if model.host?[.both] == true {
                rule
                setting("Both cameras", "person.crop.circle.fill", Binding(
                    get: { options.ruleEnabled(.both) }, set: { options.setRule(.both, $0) }),
                        "Record both cameras with sound in Scope and Handheld. End on me is separate.")
                hostNote(.both)
                if model.frontRuleUnavailable(options) {
                    note(options.scope && Capture.supportsHandheldPair
                         ? "Rear camera only in Scope. Try Handheld."
                         : "Both cameras requested. Rear camera only right now.").padding(.bottom, 10)
                }
            }
        }
        Button { showingHostCode = true } label: {
            HStack {
                Label("Host rules", systemImage: "number")
                Spacer()
                if model.frontRuleUnavailable(options) {
                    Text("rear only").font(.brandDetail).foregroundStyle(Color.warning)
                } else if model.host?.differs(from: options) == true {
                    Text("changed").font(.brandDetail).foregroundStyle(Color.warning)
                }
                Image(systemName: "chevron.right")
            }.padding(14).cardSurface()
        }.buttonStyle(.plain)
        Button {
            model.refreshRecent()
            model.showingRecent = true
        } label: {
            HStack {
                Label("Recent clips", systemImage: "clock.arrow.circlepath")
                Spacer()
                Text(String(model.recent.count))
                Image(systemName: "chevron.right")
            }.padding(14).cardSurface()
        }.buttonStyle(.plain)
        Link(destination: URL(string: "https://splashycam.shop/buy")!) {
            HStack {
                Label("Shop optional phone mount", systemImage: "cart")
                Spacer()
                Image(systemName: "arrow.up.right")
            }.padding(14).cardSurface()
        }
    }

    @ViewBuilder private func hostNote(_ rule: ClipRule) -> some View {
        if model.host?.changed(rule, in: options) == true {
            HostNote().padding(.bottom, 8)
        }
    }

    @ViewBuilder private var activeExtras: some View {
        if options.look != .none {
            activeRow(options.look.rawValue + " filter") { options.look = .none }
        }
        if model.host?[.both] != true && options.scope && options.filmMeToo == true {
            activeRow("Film me too") { options.filmMeToo = false }
        }
        if model.host?[.both] != true && !options.scope && options.face != .off {
            activeRow("Front camera · " + options.face.rawValue) { frontEnabled.wrappedValue = false }
        }
        if options.raise {
            activeRow("Raise to record") { options.raise = false }
        }
        if options.leftHanded == true && options.scope {
            activeRow("Left-handed") { options.leftHanded = false }
        }
    }

    private func activeRow(_ label: String, off: @escaping () -> Void) -> some View {
        HStack {
            Text(label + " is on").fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Turn off", action: off).buttonStyle(SplashButton(fill: .white, compact: true))
                .fixedSize().dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilityLabel("Turn off " + label)
        }.padding(.horizontal, 12).padding(.vertical, 4).cardSurface(.sky)
    }

    @ViewBuilder private var cameraSettings: some View {
        group("Camera setup") {
            if options.scope {
                if Capture.supportsScopePair && model.host?[.both] != true {
                    setting("film me too", "person.crop.circle.fill", Binding(
                        get: { options.filmMeToo == true }, set: { options.filmMeToo = $0 }
                    ), "Record both the 0.5× view and your face in HD. Choose the layout when saving.")
                    rule
                }
            } else {
                if model.host?[.both] != true {
                    setting("Front camera", "person.crop.circle.fill", frontEnabled,
                            "Record the front and rear cameras with sound.")
                }
                if options.face != .off {
                    SplashSegments("Front camera layout", selection: $options.face,
                                   [(.bubble, "Bubble"), (.split, "Split")])
                    note(options.face == .bubble ? "Your face appears in a small circle." : "Each camera gets its own panel.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6).padding(.bottom, 12)
                }
                rule
            }
            HStack(spacing: 10) {
                symbol("camera.filters")
                Text("Filter")
                Spacer(minLength: 0)
                Picker("Filter", selection: $options.look) {
                    ForEach(Look.allCases, id: \.self) { Text($0.rawValue) }
                }.labelsHidden().pickerStyle(.menu)
            }.frame(minHeight: 56)
            if options.look == .night {
                note("Night changes the colors only.").padding(.bottom, 10)
            }
        }
        .animation(.snappy(duration: 0.22), value: options.face != .off)
        group("Recording controls") {
            setting("Raise to record", "iphone.gen3", $options.raise,
                    "Lift to start recording video and sound automatically. Lower to stop.")
            if #available(iOS 17.2, *) {
                rule
                setting("Volume buttons", "speaker.wave.2.fill", $options.volume,
                        "Press to start or stop recording.")
            }
        }
        note("Recording settings save automatically.")
            .frame(maxWidth: .infinity).multilineTextAlignment(.center)
    }

    @ViewBuilder private var aiming: some View {
        group("Crosshair") {
            setting("Crosshair in clips", "plus.viewfinder", $options.decoration,
                    "The live scope always shows the crosshair.")
            hostNote(.crosshair)
            Button { editing = true } label: {
                HStack(spacing: 12) {
                    Image(decorative: options.ink.artwork(), scale: 1)
                        .resizable().frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Edit crosshair").font(.headlineBrand(17))
                        Text(options.ink.style.rawValue.capitalized).font(.brandDetail)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.headline)
                }.foregroundStyle(Color.cream).padding(12)
                    .background(Color.navy, in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain).padding(.bottom, 12)
        }
        group("Mount") {
            setting("Left-handed", "arrow.left.arrow.right", Binding(
                get: { options.leftHanded == true }, set: { options.leftHanded = $0 }),
                "Swap the landscape controls and status panels.")
            rule
            VStack(alignment: .leading, spacing: 6) {
                let custom = options.sights?[model.sightKey] != nil
                Text(custom ? "Custom aim" : "Automatic aim")
                if let camera = model.camera {
                    let orientation = turn == 0 ? "Side" : turn > 0 ? "Top · Camera left" : "Top · Camera right"
                    let lens = camera.lens == "ultra" ? "Ultrawide" : camera.lens == "tele" ? "Telephoto" : "Main"
                    note("\(orientation) · \(lens) camera")
                } else {
                    note("Start the camera to adjust your aim.")
                }
                HStack(spacing: 14) {
                    Button("Adjust aim") {
                        model.beginCalibration()
                        done()
                    }.buttonStyle(SplashButton(fill: .sky, compact: true))
                    .accessibilityHint("Lets you tap where the water hit.")
                    Button("Reset aim") {
                        options.setAim(nil, for: model.sightKey)
                        model.refreshSight(options)
                    }.buttonStyle(SplashButton(fill: .cream, compact: true))
                        .disabled(!custom)
                }.disabled(model.camera == nil)
                if model.camera != nil && options.previousAims?[model.sightKey] != nil {
                    Button {
                        options.undoAim(for: model.sightKey)
                        model.refreshSight(options)
                    } label: {
                        Label("Undo last aim change", systemImage: "arrow.uturn.backward")
                    }.frame(minHeight: 44)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
        }
    }

    @ViewBuilder private var displaySettings: some View {
        note("Choose what appears while recording and in Stats, Reaction and Bubble clips.")
            .padding(.horizontal, 4)
        group("Recording overlays") {
            setting("REC indicator", "record.circle", visibility(.rec))
            rule
            setting("Recording timer", "timer", $options.timer)
            rule
            setting("Camera clock", "clock.fill", $options.clock, "Show the date and time before and during recording in Scope and Handheld. Saved videos use the separate Date and time setting.")
            rule
            setting("Frame corners", "viewfinder", visibility(.corners))
        }
        group("Recording stats") {
            setting("Zoom", "magnifyingglass", $options.zoom, "Shortcuts and starting zoom.")
            rule
            setting("Speed label", "speedometer", visibility(.speed))
            rule
            setting("Filter name", "camera.filters", visibility(.filter))
            rule
            setting("Capture orientation", "iphone.landscape", visibility(.orientation))
        }
    }

    private func group<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headlineBrand(20)).padding(.leading, 4).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: rows)
                .padding(.horizontal, 14)
                .sticker(RoundedRectangle(cornerRadius: 20), depth: 2, line: 2)
        }
    }

    private var rule: some View {
        Rectangle().fill(Color.navy.opacity(0.13)).frame(height: 1).padding(.leading, 42)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.brandDetail).foregroundStyle(Color.navy.opacity(0.8))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func setting(_ title: String, _ icon: String, _ value: Binding<Bool>, _ detail: String = "") -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 10) {
                symbol(icon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if !detail.isEmpty { note(detail) }
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(.sky).padding(.vertical, detail.isEmpty ? 9 : 13).frame(minHeight: 54)
    }

    private func visibility(_ item: HUDItem) -> Binding<Bool> {
        Binding(get: { options.shows(item) }, set: { visible in
            var hidden = options.hiddenHUD ?? []
            if visible { hidden.remove(item) } else { hidden.insert(item) }
            options.hiddenHUD = hidden.isEmpty ? nil : hidden
        })
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 16, weight: .bold))
            .frame(width: 32, height: 32)
            .background(Color.sky.opacity(0.24), in: Circle()).accessibilityHidden(true)
    }
}

struct RecentList: View {
    @ObservedObject var model: CameraModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var deleting: RecentClip?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    Text("Originals stay on this iPhone for 48 hours, even after you trim, save or leave review. An open clip stays available until you leave review. Save to Photos to keep a copy.")
                        .font(.body)
                    if model.lowStorage {
                        Label("Low storage. Free up space before recording or saving.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.warning)
                    }
                    if !model.recentError.isEmpty { Text(model.recentError).foregroundStyle(Color.warning) }
                    if model.recent.isEmpty {
                        ContentUnavailableView("No recent clips", systemImage: "film")
                    }
                    ForEach(model.recent) { item in
                        VStack(alignment: .leading, spacing: 10) {
                            RecentSummary(item: item)
                            let actions = typeSize >= .xxLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                            actions {
                                Button { model.reopen(item, action: .play) } label: {
                                    Text("Play").frame(maxWidth: .infinity)
                                }
                                Button { model.reopen(item, action: .edit) } label: {
                                    Text("Re-edit").frame(maxWidth: .infinity)
                                }
                                Button { model.reopen(item, action: .save) } label: {
                                    Text("Save").frame(maxWidth: .infinity)
                                }
                            }.buttonStyle(SplashButton(fill: .sky, compact: true))
                            Button(role: .destructive) { deleting = item } label: {
                                Text("Delete now").frame(minHeight: 44).contentShape(Rectangle())
                            }.foregroundStyle(Color.warning)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(16).cardSurface()
                    }
                }.padding()
            }
            .background(SplashBackdrop()).foregroundStyle(Color.navy)
            .navigationTitle("Recent clips").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { model.showingRecent = false } }
            .alert("Permanently delete this original?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), presenting: deleting) { item in
                Button("Delete now", role: .destructive) {
                    do { try RecentClips.shared.delete(item); model.refreshRecent() }
                    catch { model.recentError = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("This can’t be undone. Copies in Photos won’t change.") }
        }.preferredColorScheme(.light)
    }
}

private struct RecentSummary: View {
    let item: RecentClip
    @State private var thumbnail: UIImage?
    @State private var length = ""

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Color.navy
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    Image(systemName: "film").foregroundStyle(Color.cream)
                }
            }.frame(width: 64, height: 72).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(StatsTime.stamp(item.take.date)).font(.headline)
                Text((item.take.dual ? "Both cameras" : "Rear camera") + length).font(.subheadline)
                Text("Expires \(StatsTime.stamp(item.expires))").font(.footnote)
                if let notice = item.take.stopNotice {
                    Text(notice).font(.footnote).foregroundStyle(Color.warning)
                }
            }
        }
        .task {
            let asset = AVURLAsset(url: item.url)
            if let seconds = try? await asset.load(.duration).seconds, seconds.isFinite && seconds > 0 {
                let total = max(1, Int(seconds.rounded()))
                length = String(format: " · %d:%02d", total / 60, total % 60)
            }
            let generator = AVAssetImageGenerator(asset: asset)
            generator.maximumSize = CGSize(width: 360, height: 320)
            guard let image = try? await generator.image(at: .zero).image, !Task.isCancelled else { return }
            let width = item.take.dual ? image.width / 2 : image.width
            guard let rear = image.cropping(to: CGRect(x: 0, y: 0, width: width, height: image.height)) else { return }
            let turn = item.take.turn
            thumbnail = UIImage(cgImage: rear, scale: 1, orientation: turn == 0 ? .up : turn > 0 ? .left : .right)
        }
    }
}
