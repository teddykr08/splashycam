import Foundation
import CoreGraphics

// Radians in the native portrait buffer, x right and y down.
struct Sight: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat

    static let model: String = {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()

    static func automatic(lens: String, turn: Int) -> Sight {
        // Portrait down becomes right for lens-left and left for lens-right.
        // Estimate a two-inch mount height at five metres in landscape.
        let offset = atan2(CGFloat(50.8), 5000)
        return Sight(x: -CGFloat(turn) * offset, y: offset)
    }
}

struct ScopeRecording: Codable {
    var sight: Sight
    var field: CGFloat
    var zoom: CGFloat
    struct Change: Codable {
        let time: Double
        let factor: CGFloat
    }
    var changes: [Change] = []

    func crop(size: CGSize, turn: Int, seconds: Double) -> SightCrop {
        let factor = changes.last { $0.time <= seconds }?.factor ?? zoom
        return SightCrop(size: size, field: field, zoom: factor, sight: sight, turn: turn)
    }
}

struct SightCrop {
    let size: CGSize
    let zoom: CGFloat
    let field: CGFloat
    let longMargin: CGFloat
    let fraction: CGFloat
    let focal: CGFloat
    let scale: CGFloat
    let shift: CGPoint
    // Reserve the same sensor-space budget at every magnification so a
    // correction made at 2× still fits when returning to 1×.
    static let overscan: CGFloat = 1.15
    static let margin = (1 - 1 / overscan) / 2
    let limited: Bool

    init(size: CGSize, field: CGFloat, zoom: CGFloat, sight: Sight?, turn: Int? = nil) {
        self.zoom = zoom
        self.field = field
        fraction = turn == nil ? 1 : turn == 0 ? 0.8 : 0.5
        longMargin = turn == nil ? Self.margin : (1 - fraction) / 2
        self.size = size
        // The format's horizontal FoV spans the long edge before rotation.
        focal = size.height / (2 * tan(field * .pi / 360))
        let dx = tan(CGFloat(sight?.x ?? 0)) * focal
        let dy = tan(CGFloat(sight?.y ?? 0)) * focal
        let mx = size.width * Self.margin, my = size.height * longMargin
        shift = CGPoint(x: min(mx, max(-mx, dx)), y: min(my, max(-my, dy)))
        // Only crop enough to cover the edge exposed by this zero.
        let inset = max(abs(shift.x) / size.width, turn == nil ? abs(shift.y) / size.height : 0)
        scale = max(zoom, 1 / (1 - 2 * inset))
        limited = abs(dx) > mx + 0.00001 || abs(dy) > my + 0.00001
    }

    // Keep the whole short edge whenever possible. The viewfinder and
    // destination then aspect-fill this same centred source rectangle.
    func window(from input: CGRect, portraitExport: Bool = false) -> CGRect {
        let k = portraitExport ? max(scale, 1 / (1 - 2 * abs(shift.y) / size.height)) : scale
        let w = input.width / k
        let h = portraitExport ? input.height / k :
            min(input.height / scale, input.height * fraction / zoom)
        return CGRect(x: input.midX + shift.x * input.width / size.width - w / 2,
                      y: input.midY - shift.y * input.height / size.height - h / 2,
                      width: w, height: h)
    }

    // Core Image uses bottom-left coordinates. The UI and shift use top-left.
    func transform(from input: CGRect, to output: CGSize) -> CGAffineTransform {
        let k = scale * output.width / input.width
        let dx = shift.x * input.width / size.width
        let dy = shift.y * input.height / size.height
        return CGAffineTransform(a: k, b: 0, c: 0, d: k,
            tx: output.width / 2 - (input.midX + dx) * k,
            ty: output.height / 2 - (input.midY - dy) * k)
    }

    func calibrate(_ tap: CGPoint, in view: CGSize, turn: Int) -> (Sight, Bool) {
        let x = tap.x - view.width / 2, y = tap.y - view.height / 2
        let sign = CGFloat(turn)
        let visible = window(from: CGRect(origin: .zero, size: size))
        let fill = turn == 0 ? max(view.width / visible.width, view.height / visible.height)
                             : max(view.height / visible.width, view.width / visible.height)
        let dx = shift.x + (turn == 0 ? x : -sign * y) / fill
        let dy = shift.y + (turn == 0 ? y : sign * x) / fill
        let mx = size.width * Self.margin, my = size.height * longMargin
        return (Sight(x: atan2(min(mx, max(-mx, dx)), focal),
                      y: atan2(min(my, max(-my, dy)), focal)), abs(dx) > mx + 0.00001 || abs(dy) > my + 0.00001)
    }
}

/// The part of a sideways scope view retained by the default rear export panel.
enum ScopeGuide {
    static func rect(view: CGSize, window: CGSize, wide: Bool, split: Bool) -> CGRect {
        let panel = split ? (wide ? CGSize(width: 1120, height: 780) : CGSize(width: 1080, height: 1008))
                          : (wide ? CGSize(width: 1920, height: 1080) : CGSize(width: 1080, height: 1920))
        let scale = max(view.width / window.height, view.height / window.width)
        let outputScale = max(panel.width / window.height, panel.height / window.width)
        let width = min(view.width, panel.width * scale / outputScale)
        let height = min(view.height, panel.height * scale / outputScale)
        return CGRect(x: (view.width - width) / 2, y: (view.height - height) / 2,
                      width: width, height: height)
    }
}
