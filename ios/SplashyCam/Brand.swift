import SwiftUI
import CoreText

// Shared with the storefront's --sc-* colors.
extension Color {
    static let sky = Color(red: 59/255, green: 180/255, blue: 242/255)
    static let tangerine = Color(red: 1, green: 138/255, blue: 30/255)
    static let cream = Color(red: 1, green: 245/255, blue: 225/255)
    static let navy = Color(red: 29/255, green: 43/255, blue: 58/255)
    static let warning = Color(red: 0.72, green: 0.11, blue: 0.11)
}

extension Font {
    static func registerBrandFonts() {
        for name in ["Fredoka", "Nunito"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    static func headlineBrand(_ size: CGFloat = 18) -> Font {
        .custom("Fredoka-Bold", size: size, relativeTo: .headline)
    }

    static let brandLabel = Font.custom("Nunito-ExtraBold", size: 16, relativeTo: .subheadline)
    static let brandDetail = Font.custom("Nunito-SemiBold", size: 13, relativeTo: .caption)
}

extension View {
    func sticker<S: InsettableShape>(_ shape: S, fill: Color = .white,
                                     depth: CGFloat = 3, line: CGFloat = 2.5) -> some View {
        background {
            shape.fill(Color.navy).offset(x: depth, y: depth)
            shape.fill(fill)
        }
        .overlay { shape.strokeBorder(Color.navy, lineWidth: line).allowsHitTesting(false) }
    }

    func cardSurface(_ fill: Color = .white) -> some View {
        sticker(RoundedRectangle(cornerRadius: 21), fill: fill)
    }

    func toolBubble(_ fill: Color = .cream) -> some View {
        font(.system(size: 20, weight: .bold))
            .foregroundStyle(Color.navy)
            .frame(width: 46, height: 46)
            .sticker(Circle(), fill: fill)
    }
}

struct SplashButton: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var fill: Color = .tangerine
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let depth: CGFloat = compact ? 2 : 3
        let shift = configuration.isPressed ? depth : 0
        configuration.label
            .font(.headlineBrand(compact ? 15 : 18))
            .foregroundStyle(Color.navy)
            .padding(.horizontal, compact ? 12 : 17)
            .frame(minHeight: compact ? 44 : 46)
            .contentShape(Rectangle())
            .sticker(Capsule(), fill: fill, depth: depth - shift, line: compact ? 2 : 2.5)
            .offset(x: shift, y: shift)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.55)
            .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: configuration.isPressed)
    }
}

struct SplashBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack {
                Color.cream
                Circle().fill(Color.sky.opacity(0.25))
                    .frame(width: width * 0.65)
                    .position(x: width * 0.1, y: geo.size.height * 0.11)
                Circle().fill(Color.tangerine.opacity(0.22))
                    .frame(width: width * 0.55)
                    .position(x: width * 0.94, y: geo.size.height * 0.76)
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

struct BrandTitle: View {
    let text: String
    var size: CGFloat = 34
    var body: some View {
        Text(text)
            .font(.headlineBrand(size))
            .foregroundStyle(Color.navy)
            .shadow(color: .tangerine, radius: 0, x: 1.6, y: 2)
            .lineLimit(1).minimumScaleFactor(0.65)
    }
}

struct CameraMark: View {
    let side: CGFloat
    var body: some View {
        Image("CameraMark").resizable().scaledToFit()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.23))
            .accessibilityHidden(true)
    }
}

// Shared by the Mods tabs, editor tabs and paired settings.
struct SplashSegments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let choices: [(Value, String)]
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, selection: Binding<Value>, _ choices: [(Value, String)]) {
        self.title = title
        _selection = selection
        self.choices = choices
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.0) { value, label in
                Button { selection = value } label: {
                    Text(label).font(.headlineBrand(17))
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selection == value {
                                Capsule().fill(Color.sky)
                                    .overlay(Capsule().strokeBorder(Color.navy, lineWidth: 2))
                                    .padding(3)
                                    .matchedGeometryEffect(id: "active", in: highlight)
                            }
                        }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(Color.navy)
        .sticker(Capsule(), depth: 2, line: 2)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: selection)
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

// Only commit deliberate horizontal strokes. Keep vertical scrolling available.
extension View {
    func onPageSwipe(_ change: @escaping (_ forward: Bool) -> Void) -> some View {
        simultaneousGesture(DragGesture(minimumDistance: 16).onEnded { drag in
            let delta = drag.translation
            guard abs(delta.width) > 1.5 * abs(delta.height),
                  abs(delta.width) >= 42 || abs(drag.predictedEndTranslation.width) >= 90 else { return }
            change(delta.width < 0)
        })
    }
}
