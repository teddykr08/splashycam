import SwiftUI

enum Look: String, Codable, CaseIterable {
    case none = "None", night = "Night", cam = "Bodycam"

    init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        self = Look(rawValue: name) ?? .none
    }

    func apply(_ image: CIImage) -> CIImage {
        switch self {
        case .none: return image
        case .night:
            return image.applyingFilter("CIFalseColor", parameters: [
                "inputColor0": CIColor(red: 0, green: 0.025, blue: 0.01),
                "inputColor1": CIColor(red: 0.5, green: 1, blue: 0.63)])
        case .cam: return image.applyingFilter("CIColorControls", parameters: ["inputContrast": 1.2, "inputSaturation": 0.58])
                .applyingFilter("CIVignette", parameters: ["inputIntensity": 1.15, "inputRadius": 1.6])
        }
    }
}

enum Mark: String, Codable, CaseIterable {
    case plus, brackets

    init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        self = Mark(rawValue: name) ?? .plus
    }
}

struct Ink: Codable, Equatable {
    var style = Mark.plus
    var rgb = 0xFFFFFF
    var size = 10.0, thickness = 5.0, gap = 5.0, opacity = 100.0
    var dot = false, outline = true
    var ui: UIColor {
        UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    func artwork() -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).image { result in
            let c = result.cgContext
            c.translateBy(x: 128, y: 128)
            c.setAlpha(opacity / 100)
            c.beginTransparencyLayer(auxiliaryInfo: nil)
            c.setLineJoin(.round)
            let g = gap * 5, t = thickness * 3
            for border in (outline ? [true, false] : [false]) {
                let color = border ? UIColor.black.withAlphaComponent(0.75) : ui
                c.setStrokeColor(color.cgColor); c.setFillColor(color.cgColor)
                c.setLineWidth(t + (border ? 10 : 0))
                c.setLineCap(border ? .square : .butt)
                for _ in 0..<4 {
                    if style == .plus {
                        c.move(to: CGPoint(x: g, y: 0)); c.addLine(to: CGPoint(x: 102, y: 0))
                    } else {
                        c.move(to: CGPoint(x: 24 + g, y: 92)); c.addLine(to: CGPoint(x: 92, y: 92))
                        c.addLine(to: CGPoint(x: 92, y: 24 + g))
                    }
                    c.rotate(by: .pi / 2)
                }
                c.strokePath()
                if dot {
                    let r = 4 + t / 2 + (border ? 5 : 0)
                    c.fillEllipse(in: CGRect(x: -r, y: -r, width: r*2, height: r*2))
                }
            }
            c.endTransparencyLayer()
        }.cgImage!
    }
}

enum HUDItem: String, Codable {
    case rec, corners, speed, filter, orientation
}

struct Options: Codable, Equatable {
    var version = 1
    var face = Face.off, look = Look.none
    var raiseChoiceMade: Bool? = true
    var raise = false, volume = true, zoom = true, timer = true
    var decoration = true
    // Honour either previous opt-out when unifying the live and saved clock.
    private var hideLiveClock: Bool?
    private var hideTimestamp: Bool?
    var showTimestamp: Bool {
        get { hideTimestamp != true && hideLiveClock != true }
        set {
            hideLiveClock = nil
            hideTimestamp = newValue ? nil : true
        }
    }
    // Absent in older settings, where all five items were visible.
    var hiddenHUD: Set<HUDItem>?
    // Optional storage keeps old recordings and saved settings decodable.
    private var showMeAtEnd: Bool?
    var endOnMe: Bool {
        get { showMeAtEnd == true }
        set { showMeAtEnd = newValue }
    }
    private var extraCopy: Bool?
    var saveCleanCopy: Bool {
        get { extraCopy == true }
        set { extraCopy = newValue }
    }
    static let advancedKey = "advancedEditing"

    var exportWide: Bool?
    var exportFull: Bool?
    var exportLayout: Layout?
    var askForTarget: Bool?
    var filmMeToo: Bool?
    var scopeLayout: Face?
    var frontLayout: Face {
        get { (scope ? scopeLayout : face) == .split ? .split : .bubble }
        set {
            if scope { scopeLayout = newValue }
            else { face = newValue }
        }
    }
    var captureFace: Face {
        scope ? (filmMeToo == true && Capture.supportsScopePair ? frontLayout : .off) : face
    }
    var sightEnabled: Bool?
    var scope: Bool { sightEnabled ?? true }
    var leftHanded: Bool?
    var sights: [String: Sight]?
    struct PreviousAim: Codable, Equatable {
        let value: Sight? // nil restores automatic aim
    }
    var previousAims: [String: PreviousAim]?

    mutating func setAim(_ value: Sight?, for key: String) {
        guard sights?[key] != value else { return }
        if previousAims == nil { previousAims = [:] }
        previousAims?[key] = PreviousAim(value: sights?[key])
        if sights == nil { sights = [:] }
        sights?[key] = value
    }

    mutating func undoAim(for key: String) {
        guard let previous = previousAims?.removeValue(forKey: key) else { return }
        if sights == nil { sights = [:] }
        sights?[key] = previous.value
    }
    func shows(_ item: HUDItem) -> Bool { hiddenHUD?.contains(item) != true }
    var ink = Ink()
    // Only store rendering preferences with the movie. Calibration lives in ScopeRecording.
    var clipAppearance: Options {
        var result = Options()
        result.exportWide = exportWide
        result.exportFull = exportFull
        result.exportLayout = exportLayout
        result.askForTarget = askForTarget
        result.extraCopy = extraCopy
        result.face = face
        result.scopeLayout = scopeLayout
        result.look = look
        result.timer = timer
        result.zoom = zoom
        result.decoration = decoration
        result.ink = ink
        result.hiddenHUD = hiddenHUD
        result.showTimestamp = showTimestamp
        return result
    }

    func showsCrosshair(host: HostRules?) -> Bool {
        decoration && (scope || host?.sets(.crosshair) == true)
    }

    func recordingTarget(_ name: String, host: HostRules?) -> String? {
        if host?.choice(.target) == false && askForTarget != true { return nil }
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func recordingAppearance(host: HostRules?) -> Options {
        var result = clipAppearance
        result.sightEnabled = scope
        result.decoration = showsCrosshair(host: host)
        return result
    }

    static let key = "SplashyCam.v1"
    static func load() -> Options {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: key), var decoded = try? JSONDecoder().decode(Options.self, from: data),
           decoded.version == 1 {
            // Older builds enabled this by default. Preserve an explicit off choice.
            if decoded.raiseChoiceMade == nil {
                decoded.raiseChoiceMade = true
                decoded.raise = false
                decoded.persist()
            }
            return decoded
        }
        var o = Options()
        o.face = Face(rawValue: defaults.string(forKey: "front") ?? "") ?? .off
        o.decoration = defaults.object(forKey: "clipCrosshair") as? Bool ?? true
        o.persist()
        return o
    }
    func persist() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
        for key in ["front","bubble","raise","clipCrosshair"] { UserDefaults.standard.removeObject(forKey: key) }
    }
}

struct InkEditor: View {
    @Binding var ink: Ink
    @Environment(\.dismiss) var dismiss
    @Binding var enabled: Bool
    var landscape = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var sliderLabelWidth: CGFloat = 80
    var body: some View {
        VStack(spacing: landscape ? 8 : 14) {
            HStack(spacing: 6) {
                Button("reset") { ink = Ink() }
                    .buttonStyle(SplashButton(fill: .white, compact: true))
                Spacer(minLength: 0)
                BrandTitle(text: "crosshair", size: 30)
                Spacer(minLength: 0)
                Button("done") { dismiss() }.buttonStyle(SplashButton())
            }.dynamicTypeSize(...DynamicTypeSize.xLarge).padding(.horizontal, 18)
            if landscape {
                HStack(spacing: 0) {
                    stylePreview
                    adjustments
                }
            } else {
                stylePreview
                adjustments
            }
        }
        .foregroundStyle(Color.navy)
        .sensoryFeedback(.selection, trigger: ink.style)
        .sensoryFeedback(.selection, trigger: inkColors.firstIndex { $0.rgb == ink.rgb }) { _, new in new != nil }
        .padding(.top, landscape ? 8 : 20).background(SplashBackdrop()).tint(.navy).preferredColorScheme(.light)
    }

    private var stylePreview: some View {
        TabView(selection: $ink.style) {
            ForEach(Mark.allCases, id: \.self) { style in
                var sample: Ink { var result = ink; result.style = style; return result }
                SampleScene(ink: sample)
                    .padding(.horizontal, 18)
                    .tag(style)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: 158)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: ink.style)
        .accessibilityLabel("Crosshair preview")
    }

    private struct Swatch {
        let name: String
        let rgb: Int
    }
    private let inkColors = [
        Swatch(name: "White", rgb: 0xFFFFFF), Swatch(name: "Mint", rgb: 0x31D69D),
        Swatch(name: "Red", rgb: 0xFF433D), Swatch(name: "Blue", rgb: 0x4C9FFF),
        Swatch(name: "Yellow", rgb: 0xFFCC50), Swatch(name: "Pink", rgb: 0xFC64B6)
    ]

    private var adjustments: some View {
        ScrollView {
            VStack(spacing: landscape ? 10 : 16) {
                Toggle("Crosshair", isOn: $enabled).tint(.sky)
                SplashSegments("Crosshair style", selection: $ink.style,
                               Mark.allCases.map { ($0, $0.rawValue) })
                    .onPageSwipe { ink.style = $0 ? .brackets : .plus }
                HStack(spacing: 0) {
                    ForEach(inkColors, id: \.rgb) { choice in
                        let hex = choice.rgb
                        var sample: Ink { var s = Ink(); s.rgb = hex; return s }
                        Button { ink.rgb = hex } label: {
                            Circle().fill(Color(uiColor: sample.ui)).frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(Color.navy, lineWidth: 1.5))
                                .padding(3).overlay(Circle().strokeBorder(ink.rgb == hex ? Color.navy : .clear, lineWidth: 2))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }.accessibilityLabel(choice.name)
                            .accessibilityAddTraits(ink.rgb == hex ? .isSelected : [])
                    }
                    ColorPicker("Custom", selection: Binding(get: { Color(uiColor: ink.ui) }, set: { color in
                        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                        if UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) {
                            func channel(_ v: CGFloat) -> Int { Int(max(0,min(255,(v*255).rounded()))) }
                            ink.rgb = channel(r)*65536 + channel(g)*256 + channel(b)
                        }
                    }), supportsOpacity: false).labelsHidden()
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                control("size", $ink.size, 4...22)
                control("thickness", $ink.thickness, 1...12)
                control("gap", $ink.gap, 0...12)
                control("opacity", $ink.opacity, 10...100)
                Divider()
                Toggle("center dot", isOn: $ink.dot).tint(.sky)
                Toggle("outline", isOn: $ink.outline).tint(.sky)
            }
            .font(.brandLabel)
            .padding(16).cardSurface().padding(.horizontal, 16).padding(.vertical, 5)
        }
    }

    func control(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).lineLimit(1).minimumScaleFactor(0.75)
                .frame(width: min(sliderLabelWidth, 128), alignment: .leading)
            Slider(value: value, in: range, step: 1).tint(.sky).accessibilityLabel(title)
            Text("\(Int(value.wrappedValue))").font(.headlineBrand(15)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(minWidth: 38, minHeight: 28).background(Color.cream, in: Capsule())
        }
    }
}

private struct SampleScene: View {
    let ink: Ink
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let size = width * ink.size / 100
            let sky = Color.sky
            let horizon = Color.cream
            ZStack {
                LinearGradient(colors:[sky,horizon],startPoint:.top,endPoint:.bottom)
                Circle().fill(Color.tangerine).frame(width:45,height:45)
                    .offset(x:width*0.28, y:-28)
                Canvas { context, bounds in
                    for k in 0..<3 {
                        let h = bounds.height * (0.53 + Double(k)*0.13)
                        var p = Path()
                        p.move(to:CGPoint(x:0,y:h))
                        p.addCurve(to:CGPoint(x:width,y:h-12),control1:CGPoint(x:width*0.35,y:h-55+Double(k*21)),control2:CGPoint(x:width*0.65,y:h+35-Double(k*16)))
                        p.addLine(to:CGPoint(x:width,y:bounds.height))
                        p.addLine(to:CGPoint(x:0,y:bounds.height))
                        p.closeSubpath()
                        let color = [Color.sky, Color.blue, Color.navy][k]
                        context.fill(p,with:.color(color.opacity(0.7)))
                    }
                }
                Image(decorative:ink.artwork(),scale:1).resizable().frame(width:size,height:size)
            }.overlay(alignment:.topLeading) {
                Text(ink.style.rawValue.uppercased()).font(.headlineBrand(12)).tracking(0.7)
                    .foregroundStyle(Color.navy).padding(.horizontal, 10).padding(.vertical, 5)
                    .sticker(Capsule(), fill: .cream, depth: 1, line: 1.5).padding(12)
            }
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 5) {
                ForEach(Mark.allCases, id: \.self) { style in
                    Capsule().fill(Color.cream.opacity(style == ink.style ? 1 : 0.5))
                        .frame(width: style == ink.style ? 17 : 6, height: 6)
                }
            }.padding(10).accessibilityHidden(true)
        }
        .frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 21)).cardSurface()
    }
}
