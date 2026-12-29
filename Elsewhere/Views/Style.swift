import SwiftUI

extension Color {
    init(hex: String) {
        let value = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(.sRGB, red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255, opacity: 1)
    }
}

extension Place {
    var accentColor: Color { Color(hex: accent) }
    var inkColor: Color { Color(hex: ink) }
    var panelColor: Color { Color(hex: ridges[2]) }
    var skyColors: [Color] { sky.map { Color(hex: $0) } }
}

/// Maps the stage to the screen. The ground is seen at a slant, so circles become ellipses.
struct StageGeometry: Equatable {
    let size: CGSize
    let top: CGFloat
    let bottom: CGFloat

    /// Even the nearest sound leaves room for you in the middle.
    static let inner = 0.3

    private var floor: CGFloat { size.height - bottom - 178 }
    private var ceiling: CGFloat { top + size.height * 0.15 + 34 }
    var center: CGPoint { CGPoint(x: size.width / 2, y: ceiling + (floor - ceiling) * 0.56) }
    var rx: CGFloat { min(size.width * 0.40, 300, size.height * 0.34) }
    var ry: CGFloat { min(rx * 0.92, (floor - ceiling) * 0.42) }
    var horizon: CGFloat { center.y - ry * 0.86 }

    func point(deg: Double, r: Double) -> CGPoint {
        let a = deg * .pi / 180, q = Self.inner + (1 - Self.inner) * r
        return CGPoint(x: center.x + CGFloat(sin(a) * q) * rx, y: center.y - CGFloat(cos(a) * q) * ry)
    }

    func spot(at p: CGPoint) -> (deg: Double, r: Double) {
        let x = Double((p.x - center.x) / rx), y = Double((p.y - center.y) / ry)
        return (atan2(x, -y) * 180 / .pi, max(0, (hypot(x, y) - Self.inner) / (1 - Self.inner)))
    }
}
