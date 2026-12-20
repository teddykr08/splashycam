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
    let url: URL
    let take: Take
    @Binding var options: Options
    let editing: Bool
    let edit: () -> Void
    let done: () -> Void
    @State private var player = AVPlayer()
    @State private var duration = 0.0
    @State private var cut = Cut()
    @State private var layout = Layout.clean
    @State private var busy = false
    @State private var playing = false
    @State private var choosing = false
    @State private var adjustingSlow = false
    @State private var problem = ""
    @State private var silent = false
    @State private var shared: URL?
    @State private var showingShare = false
    @State private var confirmDelete = false
    @State private var editInk = false
    @State private var loading = true
    @State private var generation = 0
    var plan: Plan { Plan(take:take,options:options,layout:layout,cut:cut) }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                BrandTitle(text: choosing ? "save as" : (editing ? "edit clip" : "review"))
                Spacer()
                Text(String(format: "%.1f s", cut.duration))
                    .font(.headlineBrand(17)).monospacedDigit()
                    .padding(.horizontal, 14).frame(minHeight: 34)
                    .sticker(Capsule(), fill: .sky, depth: 2, line: 2)
            }.padding(.horizontal, 20).padding(.top, 6)
            PlayerSurface(player:player)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 18))
                .overlay(alignment:.bottom) {
                    if loading { ProgressView().tint(.white).padding() }
                    else if !playing {
                        Image(systemName:"play.fill").toolBubble(.tangerine).padding(.bottom, 18)
                    }
                }
                .padding(3).cardSurface(.navy).padding(.horizontal, 16)
                .contentShape(Rectangle()).onTapGesture { playback() }
                .accessibilityLabel(playing ? "Pause" : "Play selection")
                .accessibilityAddTraits(.isButton).accessibilityAction { playback() }
            if silent { Text("This clip has no audio.").font(.brandDetail).foregroundStyle(Color.warning) }
            if !problem.isEmpty { Text(problem).font(.brandDetail).foregroundStyle(Color.warning).padding(.horizontal) }
            VStack(spacing:12) {
                if choosing { layouts }
                else if editing { trim }
                HStack(spacing: 12) {
                    Button {
                        if choosing { choosing = false }
                        else { confirmDelete = true }
                    } label: {
                        Text(choosing ? "back" : "delete")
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
        .confirmationDialog("Delete this unsaved clip?",isPresented:$confirmDelete,titleVisibility:.visible) {
            Button("Delete clip",role:.destructive) { pause(); player.replaceCurrentItem(with:nil); done() }
        }
        .sheet(isPresented:$showingShare,onDismiss:done) { if let shared { Share(url:shared) } }
        .sheet(isPresented:$editInk,onDismiss:{ refresh() }) { InkEditor(ink: $options.ink, enabled: $options.decoration) }
        .task {
            do {
                let asset = AVURLAsset(url:url)
                guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw Failure("Missing video.") }
                let length = try await video.load(.timeRange).duration.seconds
                #if !targetEnvironment(simulator)
                silent = try await asset.loadTracks(withMediaType:.audio).isEmpty
                #endif
                guard length.isFinite && length > 0 else { throw Failure("Clip could not be read.") }
                duration = length
                cut = Cut(start:0,end:length,from:length*0.375,to:length*0.625)
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                #if DEBUG && targetEnvironment(simulator)
                choosing = CommandLine.arguments.contains("-saveAs")
                #endif
                refresh()
            } catch { problem = error.localizedDescription }
        }
        .onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemDidPlayToEndTime)) { event in
            if let item = event.object as? AVPlayerItem, item === player.currentItem {
                pause(); player.seek(to:.zero)
            }
        }
        .onDisappear { pause() }
    }

    func layoutSymbol(_ choice: Layout) -> String {
        switch choice {
        case .stats: return "chart.bar.fill"
        case .clean, .original: return "rectangle.portrait"
        case .bubble: return "person.crop.circle"
        case .reaction: return "rectangle.split.1x2"
        }
    }

    var layouts: some View {
        VStack(spacing:6) {
            ForEach(Layout.allCases.filter { $0 != .original && (take.dual || ($0 != .reaction && $0 != .bubble)) },id:\.self) { choice in
                Button {
                    layout = choice
                    refresh()
                } label: {
                    HStack {
                        Image(systemName: layoutSymbol(choice)).frame(width: 24).accessibilityHidden(true)
                        Text(choice.rawValue).font(.headlineBrand())
                        Spacer()
                        if layout == choice { Image(systemName:"checkmark.circle.fill") }
                    }.padding(.horizontal,14).frame(minHeight:44)
                        .sticker(RoundedRectangle(cornerRadius: 15),
                                 fill: layout == choice ? .sky : .cream, depth: 0, line: 2)
                }.foregroundStyle(Color.navy)
                .accessibilityAddTraits(layout == choice ? .isSelected : [])
            }
            HStack {
                Toggle("crosshair in the clip",isOn:$options.decoration).font(.brandLabel).tint(.sky)
                    .onChange(of:options.decoration) { _,_ in refresh() }
                Button("edit") { pause(); editInk = true }.buttonStyle(SplashButton(fill: .cream, compact: true))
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
            if adjustingSlow {
                Picker("Playback speed",selection:$cut.speed) {
                    Text("1×").tag(1.0)
                    Text("0.5×").tag(0.5)
                    Text("0.25×").tag(0.25)
                }.pickerStyle(.segmented).onChange(of:cut.speed) { _,_ in refresh() }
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
            }.onEnded { _ in refresh() })
    }

    func pause() { playing = false; player.pause() }
    func playback() {
        guard !loading else { return }
        if playing { pause() } else { playing = true; player.play() }
    }
    func refresh() {
        pause()
        generation += 1
        let token = generation, snapshot = plan
        loading = true
        problem = ""
        Task {
            do {
                let (source,composition) = try await snapshot.make(url)
                guard generation == token else { return }
                let item = AVPlayerItem(asset:source)
                item.videoComposition = composition
                item.audioTimePitchAlgorithm = .timeDomain
                player.replaceCurrentItem(with:item)
                loading = false
            } catch {
                if generation == token { problem = error.localizedDescription }
            }
        }
    }
    func save() {
        busy = true
        Task {
            defer { busy = false }
            do {
                shared = try await plan.save(url)
                player.replaceCurrentItem(with:nil)
                showingShare = true
            } catch { problem = error.localizedDescription }
        }
    }
}

private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) { (view.layer as? AVPlayerLayer)?.player = player }
}
