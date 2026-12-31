import SwiftUI

/// The painted landscape. It reads the mix: rain falls when rain plays,
/// lightning comes before thunder, and fires glow where you put them.
struct SceneView: View {
    @Environment(Field.self) private var field
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let place: Place
    let geometry: StageGeometry
    @State private var motion = Motion()

    /// Distance travelled by the train, kept between frames.
    final class Motion { var travelled = 0.0; var last = 0.0 }

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 30)) { timeline in
            let painter = Painter(
                place: place, g: geometry, t: timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000),
                items: field.items, wild: field.wild, gust: field.gust, yaw: field.yaw, playing: field.playing,
                flash: flash(at: timeline.date), still: reduceMotion, motion: motion)
            Canvas { context, size in painter.paint(context, size) }
        }
        .accessibilityHidden(true)
    }

    private func flash(at date: Date) -> Double {
        let age = date.timeIntervalSince(field.struck)
        guard age >= 0, age < 0.7, !reduceMotion else { return 0 }
        // Two quick strokes and a fade, like the real thing.
        let shape = age < 0.12 ? 1 : age < 0.2 ? 0.25 : max(0, 0.7 - age) * 1.4
        return shape * field.strikeStrength
    }
}

/// Repeatable random numbers, so the scenery never jumps between frames.
private struct Seeded {
    private var s: Int
    init(_ seed: Int) { s = max(1, abs(seed) % 2_147_483_646) }
    mutating func next() -> Double {
        s = s * 16_807 % 2_147_483_647
        return Double(s) / 2_147_483_647
    }
}

private struct Speck {
    let x, y, z, phase: Double
    static func field(_ count: Int, seed: Int) -> [Speck] {
        var random = Seeded(seed)
        return (0..<count).map { _ in
            Speck(x: random.next(), y: random.next(), z: random.next(), phase: random.next() * 6)
        }
    }
    static let stars = field(130, seed: 91)
    static let drops = field(260, seed: 407)
    static let flies = field(26, seed: 733)
}

private struct Painter {
    let place: Place
    let g: StageGeometry
    let t: Double
    let items: [Field.Item]
    let wild: Double
    let gust: Double
    let yaw: Double
    let playing: Bool
    let flash: Double
    let still: Bool
    let motion: SceneView.Motion

    private func level(_ effect: Sound.Effect) -> Double {
        guard playing else { return 0 }
        return items.reduce(0) { $0 + ($1.sound.fx == effect ? pow(1 - min(1, $1.shown), 0.8) : 0) }
    }

    func paint(_ c: GraphicsContext, _ size: CGSize) {
        let step = min(0.1, max(0, t - motion.last))
        motion.last = t
        motion.travelled += step * level(.train) * 190

        sky(c, size)
        land(c, size)
        ground(c, size)
        firelight(c)
        rings(c)
        air(c, size)
        if flash > 0 {
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: "#e6eeff").opacity(flash * 0.4)))
        }
    }

    // MARK: Sky

    private func sky(_ c: GraphicsContext, _ size: CGSize) {
        let colors = place.skyColors
        let gradient = Gradient(stops: [.init(color: colors[0], location: 0), .init(color: colors[1], location: 0.55), .init(color: colors[2], location: 1)])
        c.fill(Path(CGRect(origin: .zero, size: size)),
               with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: g.horizon + 10)))

        if place.stars > 0 {
            for star in Speck.stars {
                let y = pow(star.y, 1.4), s = 0.8 + star.z * 1.4
                let glow = place.stars * (1 - y) * (0.25 + 0.6 * star.z) * (0.75 + 0.25 * sin(t / 0.9 + star.phase))
                c.fill(Path(ellipseIn: CGRect(x: star.x * size.width, y: y * g.horizon, width: s, height: s)), with: .color(.white.opacity(glow)))
            }
        }
        if let moon = place.moon {
            let radius = max(18, moon.size * min(size.width, 560) * 1.25)
            let at = CGPoint(x: moon.x * size.width, y: g.top * 0.6 + moon.y * size.height + 12)
            let tint = Color(hex: moon.color)
            c.fill(circle(at, radius * 5), with: .radialGradient(Gradient(colors: [tint.opacity(0.32), tint.opacity(0)]), center: at, startRadius: radius * 0.8, endRadius: radius * 5))
            c.fill(circle(at, radius), with: .color(tint))
            for (x, y, q) in [(-0.3, -0.2, 0.24), (0.25, 0.1, 0.32), (-0.1, 0.45, 0.18)] {
                c.fill(circle(CGPoint(x: at.x + x * radius, y: at.y + y * radius), q * radius), with: .color(colors[1].opacity(0.16)))
            }
        }
        if place.shape == .reef {
            var light = c
            light.blendMode = .screen
            let depth = g.horizon * 1.5
            for i in 0..<5 {
                let x = size.width * (0.1 + Double(i) * 0.22) + sin(t / 4 + Double(i) * 2) * 30
                var ray = Path()
                ray.move(to: CGPoint(x: x, y: -5))
                ray.addLine(to: CGPoint(x: x + 40, y: -5))
                ray.addLine(to: CGPoint(x: x + 130, y: depth))
                ray.addLine(to: CGPoint(x: x - 30, y: depth))
                ray.closeSubpath()
                let glow = Color(hex: "#beffF5")
                light.fill(ray, with: .linearGradient(Gradient(colors: [glow.opacity(0.24), glow.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: depth)))
            }
        }
    }

    // MARK: Land

    private func land(_ c: GraphicsContext, _ size: CGSize) {
        let sway = still ? 0 : sin(t / 0.9) * (0.25 + wild * 0.8) + gust * (0.3 + wild * 2)
        let height = min(76, size.height * 0.085)
        for i in 0..<3 {
            let shelf = place.shape == .shelves
            let base = g.horizon - height * (shelf ? 1.7 - Double(i) * 0.85 : 0.75 - Double(i) * 0.34)
            let amp = height * (shelf ? 0.5 : [0.9, 0.75, 0.5][i])
            let offset = motion.travelled * [0.12, 0.4, 1][i]
            let color = Color(hex: place.ridges[i])
            c.fill(ridge(i, base: base, amp: amp, offset: offset, width: size.width, depth: size.height), with: .color(color))
            if place.shape == .pines, i > 0 { c.fill(pines(i, base: base, amp: amp, offset: offset, sway: sway, width: size.width), with: .color(color)) }
            if place.shape == .reef, i > 0 { c.stroke(weed(i, base: base, amp: amp, width: size.width), with: .color(color), style: StrokeStyle(lineWidth: CGFloat(i) * 4, lineCap: .round)) }
            if place.shape == .village, i > 0 { village(c, i, base: base, amp: amp, offset: offset, width: size.width, color: color) }
            if shelf { books(c, i, base: base, height: height * 0.36, width: size.width) }
        }
        if place.shape == .city {
            var random = Seeded(41)
            for _ in 0..<46 {
                let x = random.next() * size.width, y = g.horizon - random.next() * height * 0.9
                if random.next() > 0.35 { c.fill(Path(CGRect(x: x, y: y, width: 3, height: 4)), with: .color(Color(hex: "#ffd696").opacity(0.75))) }
            }
        }
    }

    private func height(_ i: Int, _ x: Double, base: Double, amp: Double, offset: Double) -> Double {
        let f = [0.0061, 0.0093, 0.0142][i], k = Double(i)
        let broad = amp * (0.5 + 0.5 * sin((x + offset) * f + k * 2.1))
        return base - broad - amp * 0.45 * sin((x + offset) * f * 2.7 + k)
    }

    private func ridge(_ i: Int, base: Double, amp: Double, offset: Double, width: Double, depth: Double) -> Path {
        var random = Seeded(77 + i * 131)
        var path = Path()
        path.move(to: CGPoint(x: -20, y: base + depth))
        switch place.shape {
        case .city, .shelves:
            var x = -20.0
            while x < width + 40 {
                let city = place.shape == .city
                let w = city ? 26 + random.next() * 46 : 7 + random.next() * 13
                let h = city ? amp * (0.5 + random.next() * 1.6) : amp * (0.75 + random.next() * 0.5)
                path.addLine(to: CGPoint(x: x, y: base - h))
                path.addLine(to: CGPoint(x: x + w, y: base - h))
                x += w
            }
        case .peaks:
            let step = [150.0, 110, 80][i]
            var k = -1
            while Double(k) * step < width + step * 2 {
                var q = Seeded(900 + (k + 40) * 31 + i * 7)
                _ = q.next()
                let x = Double(k) * step
                path.addLine(to: CGPoint(x: x, y: base))
                let tip = x + step * (0.35 + q.next() * 0.3)
                path.addLine(to: CGPoint(x: tip, y: base - amp * (0.8 + q.next() * 1.3)))
                k += 1
            }
        default:
            for x in stride(from: -20.0, through: width + 20, by: 10) {
                path.addLine(to: CGPoint(x: x, y: height(i, x, base: base, amp: amp, offset: offset)))
            }
        }
        path.addLine(to: CGPoint(x: width + 20, y: base + depth))
        path.closeSubpath()
        return path
    }

    private func pines(_ i: Int, base: Double, amp: Double, offset: Double, sway: Double, width: Double) -> Path {
        let step = i == 1 ? 17.0 : 30.0
        var path = Path()
        var k = Int(offset / step) - 1
        while Double(k) * step - offset < width + 40 {
            var q = Seeded(3 + (k % 97 + 97) * 53 + i * 11)
            _ = q.next()
            let x = Double(k) * step - offset + q.next() * step * 0.8
            let h = (i == 1 ? 26.0 : 50.0) * (0.6 + q.next() * 0.9)
            let w = h * 0.25
            let b = height(i, x, base: base, amp: amp, offset: offset) + 6
            let s = sway * h * 0.07 * (0.6 + q.next() * 0.8)
            for (low, high, wide) in [(0.0, 0.5, 1.0), (0.26, 0.76, 0.76), (0.52, 1.0, 0.5)] {
                path.move(to: CGPoint(x: x - w * wide + s * low, y: b - h * low))
                path.addLine(to: CGPoint(x: x + s * high * 1.2, y: b - h * high))
                path.addLine(to: CGPoint(x: x + w * wide + s * low, y: b - h * low))
                path.closeSubpath()
            }
            k += 1
        }
        return path
    }

    /// Houses, a church and round trees. Windows light up after dark or in snow, when the chimneys smoke too.
    private func village(_ c: GraphicsContext, _ i: Int, base: Double, amp: Double, offset: Double, width: Double, color: Color) {
        let near = i == 2
        let step = near ? 82.0 : 46.0, scale = near ? 1.75 : 1.0
        let lit = min(1, place.stars * 1.6 + (place.snow ? 0.7 : 0))
        var walls = Path(), windows = Path()
        var k = Int(offset / step) - 1
        while Double(k) * step - offset < width + step {
            let slot = (k % 97 + 97) % 97
            var q = Seeded(11 + slot * 59 + i * 17)
            _ = q.next()
            let x = Double(k) * step - offset + q.next() * step * 0.35
            let floor = height(i, x, base: base, amp: amp, offset: offset) + 2
            let kind = q.next()
            k += 1
            if !near, slot % 8 == 3 {
                // The church: a nave, a tower and its spire.
                walls.addPath(house(x: x + 13, floor: floor, w: 22, wall: 11, roof: 9))
                walls.addRect(CGRect(x: x - 5, y: floor - 28, width: 10, height: 36))
                walls.move(to: CGPoint(x: x - 6.5, y: floor - 28))
                walls.addLine(to: CGPoint(x: x, y: floor - 50))
                walls.addLine(to: CGPoint(x: x + 6.5, y: floor - 28))
                walls.closeSubpath()
                windows.addRect(CGRect(x: x - 1.25, y: floor - 24, width: 2.5, height: 5))
            } else if kind < 0.3 {
                let r = (7 + q.next() * 4) * scale
                walls.addRect(CGRect(x: x - scale, y: floor - r, width: scale * 2, height: r + 8))
                walls.addEllipse(in: CGRect(x: x - r, y: floor - r * 2.7, width: r * 2, height: r * 2.1))
            } else {
                let w = (19 + q.next() * 8) * scale, wall = (8 + q.next() * 3) * scale, roof = (8 + q.next() * 4) * scale
                walls.addPath(house(x: x, floor: floor, w: w, wall: wall, roof: roof))
                let chimney = CGRect(x: x + w * 0.2, y: floor - wall - roof * 0.95, width: 3 * scale, height: roof * 0.7)
                walls.addRect(chimney)
                for side in [-0.24, 0.14] where q.next() > 0.3 {
                    windows.addRect(CGRect(x: x + w * side, y: floor - wall * 0.75, width: 2.6 * scale, height: 3.2 * scale))
                }
                if lit > 0, q.next() > 0.35 { smoke(c, from: CGPoint(x: chimney.midX, y: chimney.minY), scale: scale, seed: Double(slot)) }
            }
        }
        c.fill(walls, with: .color(color))
        if lit > 0 { c.fill(windows, with: .color(Color(hex: "#ffd696").opacity(0.85 * lit))) }
    }

    private func house(x: Double, floor: Double, w: Double, wall: Double, roof: Double) -> Path {
        // Walls run deep, so the downhill side still meets the slope.
        var path = Path(CGRect(x: x - w / 2, y: floor - wall, width: w, height: wall + w * 0.6))
        path.move(to: CGPoint(x: x - w * 0.6, y: floor - wall))
        path.addLine(to: CGPoint(x: x, y: floor - wall - roof))
        path.addLine(to: CGPoint(x: x + w * 0.6, y: floor - wall))
        path.closeSubpath()
        return path
    }

    private func smoke(_ c: GraphicsContext, from: CGPoint, scale: Double, seed: Double) {
        let lean = 6 + wild * 22 + gust * 14
        for i in 0..<6 {
            let u = (Double(i) / 6 + (still ? 0 : t / 9) + seed * 0.37).truncatingRemainder(dividingBy: 1)
            let at = CGPoint(x: from.x + (u * u * lean + sin(u * 5 + seed) * 2 * u) * scale, y: from.y - u * 26 * scale)
            c.fill(circle(at, (1.4 + u * 4.5) * scale), with: .color(.white.opacity(0.2 * sin(min(1, u * 1.15 + 0.12) * .pi))))
        }
    }

    private func weed(_ i: Int, base: Double, amp: Double, width: Double) -> Path {
        var random = Seeded(612 + i * 19)
        var path = Path()
        for k in 0..<Int(width / 26) {
            let x = Double(k) * 26 + random.next() * 20
            let h = 22 + random.next() * 50 * Double(i) * 0.7
            let s = sin(t / 1.4 + Double(k)) * 9
            let y = height(i, x, base: base, amp: amp, offset: 0)
            path.move(to: CGPoint(x: x, y: y + 8))
            path.addQuadCurve(to: CGPoint(x: x + s, y: y - h), control: CGPoint(x: x - s, y: y - h * 0.5))
        }
        return path
    }

    private func books(_ c: GraphicsContext, _ i: Int, base: Double, height: Double, width: Double) {
        var random = Seeded(23 + i * 9)
        var x = 0.0
        while x < width {
            let w = 3 + random.next() * 5
            c.fill(Path(CGRect(x: x, y: base - height, width: w, height: height)), with: .color(place.accentColor.opacity(0.1 + random.next() * 0.28)))
            x += 9 + random.next() * 22
        }
        c.fill(Path(CGRect(x: 0, y: base, width: width, height: 5)), with: .color(place.skyColors[2].opacity(0.3)))
    }

    // MARK: Ground

    private func ground(_ c: GraphicsContext, _ size: CGSize) {
        let area = CGRect(x: 0, y: g.horizon, width: size.width, height: size.height - g.horizon)
        let colors = place.ground.map { Color(hex: $0) }
        c.fill(Path(area), with: .linearGradient(Gradient(stops: [.init(color: colors[0], location: 0), .init(color: colors[1], location: 0.75)]),
                                                 startPoint: CGPoint(x: 0, y: area.minY), endPoint: CGPoint(x: 0, y: area.maxY)))
        let waves = min(1, level(.waves))
        guard waves > 0 || place.shape == .dunes else { return }
        for i in 0..<7 {
            let u = (Double(i) / 7 + t / 26).truncatingRemainder(dividingBy: 1)
            let y = g.horizon + 4 + u * u * area.height * 0.5
            var line = Path()
            line.move(to: CGPoint(x: -20, y: y))
            for x in stride(from: -10.0, through: size.width + 14, by: 14) {
                line.addLine(to: CGPoint(x: x, y: y + sin(x * 0.018 + Double(i) * 1.7 + t / 1.5) * (2 + u * 8)))
            }
            c.stroke(line, with: .color(Color(hex: "#ebfaf8").opacity((0.5 * waves + 0.12) * sin(u * .pi))), lineWidth: 1 + u * 3)
        }
    }

    private func firelight(_ c: GraphicsContext) {
        for item in items where item.sound.fx == .fire {
            let at = g.point(deg: item.deg, r: min(1, item.shown))
            let flicker = playing ? 0.8 + 0.2 * sin(t / 0.09) * sin(t / 0.143) + 0.1 * sin(t / 0.041) : 0.3
            let radius = g.rx * (1.1 - 0.3 * min(1, item.shown))
            var glow = c
            glow.blendMode = .screen
            glow.translateBy(x: at.x, y: at.y)
            glow.scaleBy(x: 1, y: 0.72)
            let stops: [Gradient.Stop] = [
                .init(color: Color(hex: "#ff9646").opacity(0.62 * flicker), location: 0),
                .init(color: Color(hex: "#dc5a28").opacity(0.25 * flicker), location: 0.4),
                .init(color: Color(hex: "#a03214").opacity(0), location: 1),
            ]
            glow.fill(circle(.zero, radius), with: .radialGradient(Gradient(stops: stops), center: .zero, startRadius: 4, endRadius: radius))
        }
    }

    private func rings(_ c: GraphicsContext) {
        for (q, strength) in [(StageGeometry.inner, 0.5), (0.65, 0.32), (1.0, 0.22)] {
            let ring = CGRect(x: g.center.x - g.rx * q, y: g.center.y - g.ry * q, width: g.rx * q * 2, height: g.ry * q * 2)
            c.stroke(Path(ellipseIn: ring), with: .color(place.accentColor.opacity(strength)), lineWidth: 1.25)
        }
        if abs(yaw) > 4 {
            // Which way you are facing, when headphones report it.
            var beam = Path()
            beam.move(to: g.center)
            for d in stride(from: yaw - 22, through: yaw + 22, by: 4) {
                let a = CGFloat(d * .pi / 180)
                beam.addLine(to: CGPoint(x: g.center.x + sin(a) * g.rx * 0.5, y: g.center.y - cos(a) * g.ry * 0.5))
            }
            beam.closeSubpath()
            c.fill(beam, with: .radialGradient(Gradient(colors: [place.accentColor.opacity(0.35), place.accentColor.opacity(0)]), center: g.center, startRadius: 0, endRadius: g.rx * 0.5))
        }
        let me = g.center
        c.fill(circle(CGPoint(x: me.x, y: me.y - 7), 4.6), with: .color(place.accentColor))
        var body = Path()
        body.move(to: CGPoint(x: me.x - 9, y: me.y + 9))
        body.addQuadCurve(to: CGPoint(x: me.x, y: me.y - 1), control: CGPoint(x: me.x - 8, y: me.y - 1))
        body.addQuadCurve(to: CGPoint(x: me.x + 9, y: me.y + 9), control: CGPoint(x: me.x + 8, y: me.y - 1))
        body.closeSubpath()
        c.fill(body, with: .color(place.accentColor))
    }

    // MARK: Air

    private func air(_ c: GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height

        let fireflies = min(1, level(.fireflies))
        if fireflies > 0 {
            for fly in Speck.flies {
                let glow = max(0, sin(t / 1.3 + fly.phase * 3)) * fireflies
                let at = CGPoint(x: fly.x * w + sin(t / 2.6 + fly.phase) * 26, y: g.horizon - 20 + fly.y * g.ry * 1.9 + cos(t / 2.1 + fly.z * 6) * 16)
                c.fill(circle(at, 7), with: .color(Color(hex: "#e2ff96").opacity(glow * 0.22)))
                c.fill(circle(at, 1.8), with: .color(Color(hex: "#f0ffbe").opacity(glow)))
            }
        }
        if level(.bubbles) > 0 {
            for (i, drop) in Speck.drops.prefix(26).enumerated() {
                let z = 0.6 + drop.z * 0.8
                let v = 1 - (drop.y + t / 16 * z).truncatingRemainder(dividingBy: 1)
                c.stroke(circle(CGPoint(x: drop.x * w + sin(t / 0.9 + Double(i)) * 8, y: v * h), 2 + z * 3), with: .color(Color(hex: "#d2fffa").opacity(0.5)), lineWidth: 1.2)
            }
        }
        if place.snow {
            for (i, flake) in Speck.drops.prefix(90).enumerated() {
                let z = 0.6 + flake.z * 0.8
                let v = (flake.y + t / 15 * z).truncatingRemainder(dividingBy: 1)
                let x = (flake.x + sin(t / 2.6 + Double(i)) * 0.02 + t / 30 * wild).truncatingRemainder(dividingBy: 1)
                c.fill(circle(CGPoint(x: (x < 0 ? x + 1 : x) * w, y: v * h), z * 1.7), with: .color(.white.opacity(0.85)))
            }
        }
        let rain = level(.rain)
        if rain > 0, !still {
            let count = Int(min(260, rain * (110 + wild * 170)))
            let slant = 0.08 + wild * 0.22 + gust * 0.16
            var streaks = Path()
            for drop in Speck.drops.prefix(count) {
                let z = 0.6 + drop.z * 0.8
                let v = (drop.y + t * (1.1 + z * 0.7)).truncatingRemainder(dividingBy: 1)
                let long = 15 * z + wild * 12
                let x = (drop.x + v * slant).truncatingRemainder(dividingBy: 1.1) * w, y = v * (h + 40) - 20
                streaks.move(to: CGPoint(x: x, y: y))
                streaks.addLine(to: CGPoint(x: x - slant * long, y: y - long))
            }
            c.stroke(streaks, with: .color(Color(hex: "#e1eef5").opacity(0.28 + flash * 0.4)), lineWidth: 1.1)
        }
    }

    private func circle(_ at: CGPoint, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2))
    }
}
