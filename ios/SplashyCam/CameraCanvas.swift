import SwiftUI

// The window stays portrait for review. Lay out the camera at its actual
// viewing dimensions, then rotate the entire coordinate system exactly once.
struct CameraCanvas<Content: View>: View {
    let turn: Int
    @ViewBuilder let content: (EdgeInsets) -> Content

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let width = geo.size.width + insets.leading + insets.trailing
            let height = geo.size.height + insets.top + insets.bottom
            let safe = turn == 0 ? insets : EdgeInsets(
                top: 0, leading: turn > 0 ? insets.top : insets.bottom,
                bottom: 0, trailing: turn > 0 ? insets.bottom : insets.top)
            content(safe)
                .frame(width: turn == 0 ? width : height, height: turn == 0 ? height : width)
                .rotationEffect(.degrees(Double(turn) * 90))
                .position(x: width / 2 - insets.leading, y: height / 2 - insets.top)
        }
    }
}

struct CameraEditor: View {
    @Binding var ink: Ink
    @Binding var enabled: Bool
    let turn: Int

    var body: some View {
        if turn == 0 {
            InkEditor(ink: $ink, enabled: $enabled)
        } else {
            CameraCanvas(turn: turn) { safe in
                InkEditor(ink: $ink, enabled: $enabled, landscape: true)
                    .padding(safe).background(Color.cream)
            }
        }
    }
}
