import Foundation
import CoreGraphics

// swiftc SplashyCam/Sight.swift Tests/SightTests.swift -o /tmp/sight && /tmp/sight
@main
struct SightTests {
    static func main() throws {
        let sensor = CGSize(width: 1080, height: 1920)
        let start = Sight(x: 0.005, y: -0.008)
        for turn in [-1, 0, 1] {
            let view = turn == 0 ? CGSize(width: 390, height: 844) : CGSize(width: 844, height: 390)
            let center = CGPoint(x: view.width / 2, y: view.height / 2)
            for field: CGFloat in [18, 70, 110] {
                let original = SightCrop(size: sensor, field: field, zoom: 1, sight: start)
                let tap = CGPoint(x: center.x + 8, y: center.y - 6)
                let (angle, limited) = original.calibrate(tap, in: view, turn: turn)
                precondition(!limited)
                let saved = try JSONEncoder().encode(angle)
                let restored = try JSONDecoder().decode(Sight.self, from: saved)
                for zoom: CGFloat in [1, 2, 5] {
                    let crop = SightCrop(size: sensor, field: field, zoom: zoom, sight: restored)
                    let hit = CGPoint(x: 540 + crop.shift.x, y: 960 - crop.shift.y)
                    let displayed = hit.applying(crop.transform(from: CGRect(origin: .zero, size: sensor), to: sensor))
                    let uhd = CGRect(x: 0, y: 0, width: 2160, height: 3840)
                    let large = SightCrop(size: uhd.size, field: field, zoom: zoom, sight: restored)
                    let reduced = CGPoint(x: hit.x * 2, y: hit.y * 2).applying(large.transform(from: uhd, to: sensor))
                    precondition(abs(reduced.x - 540) < 1e-7 && abs(reduced.y - 960) < 1e-7)
                    precondition(abs(displayed.x - 540) < 1e-7 && abs(displayed.y - 960) < 1e-7)
                    let dx = (crop.shift.x - original.shift.x) * original.scale * 844 / 1920
                    let dy = (crop.shift.y - original.shift.y) * original.scale * 844 / 1920
                    let screenX = turn == 0 ? dx : CGFloat(turn) * dy
                    let screenY = turn == 0 ? dy : -CGFloat(turn) * dx
                    precondition(abs(screenX - 8) < 1e-7 && abs(screenY + 6) < 1e-7)
                    let (again, _) = crop.calibrate(center, in: view, turn: turn)
                    precondition(abs(again.x - angle.x) < 1e-8 && abs(again.y - angle.y) < 1e-8)
                    let (edge, clamped) = crop.calibrate(.zero, in: view, turn: turn)
                    if zoom == 1 { precondition(clamped) }
                    let wide = SightCrop(size: sensor, field: field, zoom: 1, sight: edge)
                    precondition(!wide.limited && wide.scale <= 1.15)
                    precondition(abs(wide.shift.x) + 540 / wide.scale <= 540.00001)
                    precondition(abs(wide.shift.y) + 960 / wide.scale <= 960.00001)
                }
            }
        }
        for turn in [-1, 0, 1] {
            let view = turn == 0 ? CGSize(width: 390, height: 675.2) : CGSize(width: 422, height: 390)
            let bounds = CGRect(origin: .zero, size: sensor)
            let initial = Sight.automatic(lens: "main", turn: turn)
            let first = SightCrop(size: sensor, field: 70, zoom: 1, sight: initial, turn: turn)
            let window = first.window(from: bounds)
            precondition(window.height == (turn == 0 ? 1536 : 960))
            precondition(window.midY < bounds.midY)
            let expectedX = bounds.midX - CGFloat(turn) * first.focal * 50.8 / 5000
            precondition(abs(window.midX - expectedX) < 0.001)
            for zoom: CGFloat in [1, 2] {
                let crop = SightCrop(size: sensor, field: 70, zoom: zoom, sight: initial, turn: turn)
                let visible = crop.window(from: bounds)
                let scale = turn == 0 ? max(view.width/visible.width, view.height/visible.height)
                                      : max(view.width/visible.height, view.height/visible.width)
                let tap = CGPoint(x: view.width/2 - 11, y: view.height/2 + 9)
                let (angle, clipped) = crop.calibrate(tap, in: view, turn: turn)
                precondition(!clipped)
                let x = visible.midX + (turn == 0 ? -11 : -9 * CGFloat(turn)) / scale
                let y = visible.midY + (turn == 0 ? -9 : 11 * CGFloat(turn)) / scale
                for factor: CGFloat in [1, 2] {
                    let saved = SightCrop(size: sensor, field: 70, zoom: factor, sight: angle, turn: turn)
                    for export in [false, true] {
                        let rect = export ? saved.available(from: bounds) : saved.window(from: bounds)
                        precondition(abs(rect.midX - x) < 1e-6 && abs(rect.midY - y) < 1e-6)
                        precondition(bounds.insetBy(dx: -0.001, dy: -0.001).contains(rect))
                    }
                }
                let (edge, limited) = crop.calibrate(CGPoint(x: -900, y: 1300), in: view, turn: turn)
                precondition(limited)
                let clamped = SightCrop(size: sensor, field: 70, zoom: 1, sight: edge, turn: turn)
                precondition(!clamped.limited)
                precondition(abs(abs(clamped.shift.y) - sensor.height * clamped.longMargin) < 1e-6)
            }
        }
        let off = SightCrop(size: sensor, field: 70, zoom: 1, sight: nil)
        precondition(off.shift == .zero && off.scale == 1)
        let sensor4K = CGRect(x: 0, y: 0, width: 2160, height: 3840)
        for sideways in [true, false] {
            for wide in [true, false] {
                let panel = ScopeGuide.box(wide: wide).size
                let view = sideways ? CGSize(width: 844, height: 390) : CGSize(width: 390, height: 844)
                let preview = ScopeGuide.Preview(available: sensor4K, view: view, sideways: sideways, panel: panel)
                let gate = preview.guide
                let k = preview.window.width / (sideways ? view.height : view.width)
                let cut = CGSize(width: gate.width*k, height: gate.height*k)
                precondition(abs(cut.width/cut.height - panel.width/panel.height) < 1e-6)
                precondition(abs(gate.midX-view.width/2) < 1e-6 && abs(gate.midY-view.height/2) < 1e-6)
                precondition(gate.width <= view.width+0.001 && gate.height <= view.height+0.001)
                if !wide {
                    precondition(abs(cut.width - (sideways ? 1944 : 2160)) < 1e-6)
                    precondition(abs(cut.height - (sideways ? 2160 : 2400)) < 1e-6)
                }
            }
        }
        print("Sight and scope guide tests passed")
    }
}
