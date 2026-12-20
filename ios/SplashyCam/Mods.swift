import SwiftUI

struct Mods: View {
    @Binding var options: Options
    let turn: Int
    let done: () -> Void
    @State private var editing = false
    @State private var showFace = false

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                CameraMark(side: 48)
                BrandTitle(text: "mods", size: 38)
                Spacer()
                Button("done", action: done).buttonStyle(SplashButton())
            }.padding(.horizontal, 18).padding(.top, 10)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    card("Clip crosshair", "plus.viewfinder", options.ink.style.rawValue + " · include in saves",
                         $options.decoration) { editing = true }
                    card("REC timer", "timer", "", $options.timer)
                    card("Zoom", "magnifyingglass", "lens shortcuts", $options.zoom)
                    card("Clock", "clock.fill", "", $options.clock)
                    card("Front camera", "person.crop.circle.fill", options.face.rawValue.lowercased(), Binding(
                        get: { options.face != .off }, set: { options.face = $0 ? .hidden : .off }
                    )) { showFace.toggle() }
                    if showFace {
                        VStack(alignment: .leading, spacing: 10) {
                            Picker("Front camera", selection: $options.face) {
                                ForEach(Face.allCases,id:\.self) { Text($0.rawValue) }
                            }.pickerStyle(.segmented)
                            Text("Hidden still records your face. Choose Off for rear camera only.").font(.brandDetail)
                        }.padding(14).cardSurface(.cream)
                    }
                    HStack(spacing: 10) {
                        symbol("camera.filters")
                        Text("Filter")
                        Spacer(minLength: 0)
                        Picker("Filter",selection:$options.look) {
                            ForEach(Look.allCases,id:\.self) { Text($0.rawValue) }
                        }.labelsHidden()
                    }.padding(.horizontal, 14).frame(minHeight: 60).cardSurface()
                    card("Raise to record", "iphone.gen3", "", $options.raise)
                    if #available(iOS 17.2, *) {
                        card("Volume button records", "speaker.wave.2.fill", "", $options.volume)
                    }
                    Text("Automatic orientation · Settings stay on this phone. Night is a color effect.")
                        .font(.brandDetail).multilineTextAlignment(.center).padding(.vertical, 8)
                }.padding(.horizontal, 16).padding(.vertical, 4)
            }
        }
        .font(.brandLabel).foregroundStyle(Color.navy)
        .background(SplashBackdrop())
        .overlay(alignment: .leading) {
            Rectangle().fill(Color.navy).frame(width: 3).ignoresSafeArea()
        }
        .onAppear {
            #if DEBUG && targetEnvironment(simulator)
            editing = CommandLine.arguments.contains("-editor")
            #endif
        }
        .tint(.navy).sheet(isPresented:$editing) { CameraEditor(ink: $options.ink, enabled: $options.decoration, turn: turn) }
    }

    func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 16, weight: .bold))
            .frame(width: 32, height: 32)
            .background(Color.sky.opacity(0.24), in: Circle()).accessibilityHidden(true)
    }

    func card(_ title: String, _ icon: String, _ detail: String, _ value: Binding<Bool>,
              edit: (() -> Void)? = nil) -> some View {
        HStack(spacing: 9) {
            symbol(icon)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if !detail.isEmpty {
                    Text(detail).font(.brandDetail).foregroundStyle(Color.navy.opacity(0.8))
                }
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let edit {
                Button("edit", action: edit)
                    .buttonStyle(SplashButton(fill: .cream, compact: true))
                    .accessibilityLabel("Edit " + title)
            }
            Toggle(title, isOn: value).labelsHidden().tint(.sky)
        }.padding(.horizontal, 14).padding(.vertical, 9).frame(minHeight: 60)
            .cardSurface()
    }
}
