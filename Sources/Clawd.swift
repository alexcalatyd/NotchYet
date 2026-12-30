// Clawd, in pixel art, on a 16×10 grid: the body plus whatever it has in its hands.

import SwiftUI

let clawdOrange = Color(red: 0.97, green: 0.52, blue: 0.34)   // a livelier Claude orange: the brighter it is, the deeper the black looks

struct Clawd: View, Animatable {
    let pose: Pose
    var px: CGFloat
    let fps: Double
    let start: Date             // when it started doing this

    var animatableData: CGFloat { get { px } set { px = newValue } }   // so it grows sharp, not scaled

    private static let silver = Color(white: 0.80), steel = Color(white: 0.52), ink = Color(white: 0.62)
    private static let paper = Color(white: 0.95), glass = Color(red: 0.55, green: 0.80, blue: 0.95)

    var body: some View {
        TimelineView(.periodic(from: start, by: 1 / fps)) { ctx in
            let t = max(0, ctx.date.timeIntervalSince(start))
            Canvas { gc, _ in draw(gc, t) }
        }
        .frame(width: 16 * px, height: 10 * px)
    }

    private func draw(_ gc: GraphicsContext, _ t: Double) {
        func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: Color) {
            gc.fill(Path(CGRect(x: CGFloat(x) * px, y: CGFloat(y) * px, width: CGFloat(w) * px, height: CGFloat(h) * px)), with: .color(c))
        }
        let blink = t.truncatingRemainder(dividingBy: 3.2) > 3.05

        /// arms: height of each one, or nil if it's drawn apart. look: where the eyes point.
        func body(x: Int = 2, y: Int = 2, arms: (Int?, Int?) = (3, 3), look: (Int, Int) = (0, 0)) {
            box(x + 2, y, 8, 6, clawdOrange)
            for leg in [2, 4, 7, 9] { box(x + leg, y + 6, 1, 2, clawdOrange) }
            if let l = arms.0 { box(x, y + l, 2, 1, clawdOrange) }
            if let r = arms.1 { box(x + 10, y + r, 2, 1, clawdOrange) }
            if !blink {   // looking sideways moves only the eye with room, so none falls off the edge
                box(x + (look.0 > 0 ? 4 : 3), y + 2 + look.1, 1, 2, .black)
                box(x + (look.0 < 0 ? 7 : 8), y + 2 + look.1, 1, 2, .black)
            }
        }

        switch pose {
        case .hop:
            let h = t < 1.6 ? abs(sin(t * 7)) * 2 : abs(sin(t * 2.2)) * 0.6
            body(y: 2 - Int(h.rounded()))
        case .wave:
            let up = Int(t * 4) % 2 == 0
            body(arms: (3, up ? nil : 3))
            if up { box(12, 4, 1, 1, clawdOrange); box(13, 2, 1, 2, clawdOrange) }
        case .think:
            body(x: 0, look: (Int(t / 1.6) % 2, -1))
            for i in 0..<(Int(t * 2.5) % 4) { box(11 + 2 * i, 1, 1, 1, Color(white: 0.85)) }
        case .type:
            let left = Int(t * 4) % 2 == 0, pause = t.truncatingRemainder(dividingBy: 2.6) > 2.1
            body(y: 1, arms: (pause || left ? 5 : 4, pause || !left ? 5 : 4), look: (0, 1))
            box(4, 6, 8, 3, Clawd.silver)          // the laptop, from behind
            box(7, 7, 2, 1, .white)
            box(3, 9, 10, 1, Clawd.steel)
        case .read:
            body(y: 1, arms: (6, 6), look: ([-1, 0, 1, 0][Int(t * 2.5) % 4], 1))
            box(3, 6, 10, 3, Clawd.paper)          // an open book
            box(3, 9, 10, 1, Clawd.steel)
            box(4, 7, 3, 1, Clawd.ink); box(9, 7, 3, 1, Clawd.ink)
            let turn = t.truncatingRemainder(dividingBy: 2.4)
            if turn > 2.0 { box(turn > 2.2 ? 5 : 9, 5, 2, 4, .white) }
            box(7, 6, 2, 4, Clawd.steel.opacity(0.55))
        case .search:
            let s = sin(t * 1.9), x = 6 + Int((s * 4).rounded())
            body(look: (s > 0.35 ? 1 : s < -0.35 ? -1 : 0, 0))
            box(x, 3, 4, 4, Clawd.glass.opacity(0.75))   // a magnifying glass
            box(x + 1, 2, 2, 1, Clawd.paper); box(x + 1, 7, 2, 1, Clawd.paper)
            box(x - 1, 3, 1, 4, Clawd.paper); box(x + 4, 3, 1, 4, Clawd.paper)
            box(x + 4, 7, 1, 1, Clawd.steel); box(x + 5, 8, 1, 1, Clawd.steel)
        }
    }
}
