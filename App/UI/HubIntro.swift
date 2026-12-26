import SwiftUI

/// The wide logos of the services, white on nothing, ready before they are needed.
@MainActor
final class HubMarks: ObservableObject {
    static let shared = HubMarks()
    @Published private(set) var images: [String: UIImage] = [:]
    private var asked = false
    /// The icon that was tapped last, and where it was.
    var tapped: (icon: URL?, frame: CGRect?) = (nil, nil)

    private static let places: [String: (path: String, name: String)] = [
        "netflix": ("network/213", "Netflix"), "disney": ("network/2739", "Disney"), "hbo": ("network/3186", "HBO"),
        "apple": ("network/2552", "Apple"), "prime": ("network/1024", "Prime"), "paramount": ("network/4330", "Paramount"),
        "hulu": ("network/453", "Hulu"), "mgm": ("network/6219", "MGM"),
    ]

    func load() async {
        guard !asked else { return }
        asked = true
        // All together, so that a logo is ready before its service is opened.
        await withTaskGroup(of: (String, UIImage?).self) { group in
            for h in Hub.all {
                guard let place = Self.places[h.id] else { continue }
                let id = h.id, brand = Hub.Brand(id: h.id, title: h.title, logo: place)
                group.addTask { @MainActor in
                    guard let url = await Taste.shared.brandLogo(brand) else { return (id, nil) }
                    return (id, await Pictures.shared.load(url))
                }
            }
            for await (id, image) in group { if let image { images[id] = image } }
        }
        if images.isEmpty { asked = false }         // no net: another time
    }
}

/// Keep the service page live below this overlay. Each presentation owns its clock
/// and its logo, so an image arriving over the network cannot change a running intro.
struct HubIntro: View {
    let hub: Hub
    let icon: URL?
    let from: CGRect?
    let done: () -> Void

    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start: Date?
    @State private var image: UIImage?
    @State private var finished = false
    @State private var beat = 0

    private var duration: Double { still ? 0.34 : 1.65 }

    var body: some View {
        GeometryReader { geometry in
            let page = geometry.frame(in: .global)
            TimelineView(.animation(paused: finished)) { clock in
                let elapsed = start.map { clock.date.timeIntervalSince($0) } ?? 0
                let t = min(1, max(0, elapsed / duration))
                let grow = still || from == nil ? 1 : 1 - pow(1 - min(1, t / 0.25), 3)
                let fade = still || from == nil ? smooth(t, 0, 0.17) : 1
                stage(page, grow, t)
                    .opacity(fade * (1 - smooth(t, still ? 0.5 : 0.83, 1)))
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
        .sensoryFeedback(.impact(weight: .light), trigger: beat)
        .task(id: still) {
            guard !finished else { return }
            image = HubMarks.shared.images[hub.id]
            start = Date()
            do {
                if still {
                    try await Task.sleep(for: .seconds(duration))
                } else {
                    try await Task.sleep(for: .milliseconds(520))
                    try Task.checkCancellation()
                    if finished { return }
                    beat += 1
                    try await Task.sleep(for: .seconds(duration - 0.52))
                }
                try Task.checkCancellation()
                finish()
            } catch { /* Overlay was removed, or Reduce Motion changed. */ }
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        done()
    }

    private func stage(_ page: CGRect, _ grow: Double, _ t: Double) -> some View {
        let local = from?.offsetBy(dx: -page.minX, dy: -page.minY)
        let rect = local ?? CGRect(origin: .zero, size: page.size)
        let w = max(1, rect.width + (page.width - rect.width) * grow)
        let h = max(1, rect.height + (page.height - rect.height) * grow)
        let scene = IntroScene(hub.id, t, still, hasLogo: image != nil)
        let unit = min(page.width / 390, page.height / 450)
        return ZStack {
            Color.black
            hub.tint.opacity(1 - grow)
            if let icon, from != nil, grow < 0.94 {
                Poster(url: icon, points: 62)
                    .frame(width: 62 + 70 * grow, height: 62 + 70 * grow)
                    .clipShape(RoundedRectangle(cornerRadius: 16 + 12 * grow, style: .continuous))
                    .opacity(1 - smooth(grow, 0.3, 0.92))
            }
            ZStack {
                Canvas { context, size in
                    context.translateBy(x: size.width / 2, y: size.height / 2)
                    context.scaleBy(x: unit, y: unit)
                    scene.paint(in: &context)
                }
                if scene.alpha > 0 {
                    mark(scene)
                        .scaleEffect(unit * scene.scale)
                        .opacity(scene.alpha)
                }
            }
            .opacity(still || from == nil ? 1 : smooth(grow, 0.5, 0.98))
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 16 * (1 - grow), style: .continuous))
        .position(x: rect.midX + (page.width / 2 - rect.midX) * grow,
                  y: rect.midY + (page.height / 2 - rect.midY) * grow)
    }

    private func mark(_ scene: IntroScene) -> some View {
        let ink = Color(introRGB: scene.ink)
        return Group {
            if let image {
                Image(uiImage: image).renderingMode(.template).resizable().scaledToFit()
            } else {
                Text(hub.title).font(.system(size: 44, weight: .heavy))
                    .minimumScaleFactor(0.55).lineLimit(1)
            }
        }
        .foregroundStyle(ink)
        .frame(width: 224, height: 112)
        .mask {
            if let lower = scene.lowerWipe {
                VStack(spacing: 0) {
                    reveal(scene.wipe).frame(height: 62)
                    reveal(lower).frame(height: 50)
                }
            } else {
                reveal(scene.wipe)
            }
        }
    }

    private func reveal(_ edge: Double) -> some View {
        LinearGradient(colors: [.white, .clear], startPoint: UnitPoint(x: edge - 0.16, y: 0),
                       endPoint: UnitPoint(x: edge, y: 0))
    }
}

private func smooth(_ t: Double, _ a: Double, _ b: Double) -> Double {
    let x = min(1, max(0, (t - a) / (b - a)))
    return x * x * (3 - 2 * x)
}

// Geometry uses a 390-point stage centered at the origin. Time runs from 0 to 1.
private struct IntroScene {
    enum Light {
        case glow(CGPoint, Double, Int, Double)
        case path([CGPoint], Double, Int, Double)
    }

    var lights: [Light] = []
    var ink = 0xffffff
    var alpha = 1.0
    var scale = 1.0
    var wipe = 1.2
    var lowerWipe: Double?

    init(_ id: String, _ t: Double, _ still: Bool, hasLogo: Bool) {
        if id == "hulu" { ink = 0x1ce783 }
        if id == "mgm" { ink = 0xffdb8e }
        if still {
            if id == "netflix" { ink = 0xff1625 }
            return
        }
        alpha = smooth(t, 0.18, 0.44)
        switch id {
        case "netflix": ribbons(t)
        case "disney": comet(t, hasLogo)
        case "hbo": iris(t)
        case "apple": prism(t)
        case "prime": smile(t, hasLogo)
        case "paramount": stars(t)
        case "hulu": pulse(t)
        case "mgm": gold(t)
        default: break
        }
    }

    private mutating func glow(_ x: Double, _ y: Double, _ r: Double, _ color: Int, _ a: Double) {
        if a > 0.001 { lights.append(.glow(CGPoint(x: x, y: y), r, color, a)) }
    }

    private mutating func line(_ points: [CGPoint], _ width: Double, _ color: Int, _ a: Double) {
        if a > 0.001 && width > 0 { lights.append(.path(points, width, color, a)) }
    }

    private mutating func spark(_ p: CGPoint, _ size: Double, _ tint: Int) {
        guard size > 0.01 else { return }
        glow(p.x, p.y, size * 3, tint, 0.75)
        glow(p.x, p.y, size, 0xffffff, 1)
        line([CGPoint(x: p.x - size, y: p.y), CGPoint(x: p.x + size, y: p.y)], 1, 0xffffff, 0.9)
        line([CGPoint(x: p.x, y: p.y - size), CGPoint(x: p.x, y: p.y + size)], 1, 0xffffff, 0.9)
    }

    // Three overlapping strips pull tight into an N, then fly past the camera.
    private mutating func ribbons(_ t: Double) {
        alpha = 0
        let rush = pow(smooth(t, 0.53, 0.88), 3)
        let z = 1 + 11 * rush
        let red = 1 - smooth(t, 0.61, 0.77)
        glow(0, 0, 205, 0x930014, 0.29 * red)
        let strips = [(-36.0, 74.0, -36.0, -74.0, 0.10, 0xb20710),
                      (36.0, 74.0, 36.0, -74.0, 0.32, 0xb20710),
                      (-36.0, -74.0, 36.0, 74.0, 0.21, 0xf00819)]
        for (x, y, X, Y, delay, color) in strips {
            let p = smooth(t, delay, delay + 0.16)
            guard p > 0 else { continue }
            let end = x + (X - x) * p
            let bottom = y + (Y - y) * p
            let quad = [CGPoint(x: (x - 17) * z, y: y * z), CGPoint(x: (x + 17) * z, y: y * z),
                        CGPoint(x: (end + 17) * z, y: bottom * z), CGPoint(x: (end - 17) * z, y: bottom * z)]
            lights.append(.path(quad, 0, color, red))
            line([quad[1], quad[2]], 1.1 * z, 0xff645b, 0.62 * red)
        }
        let colors = [0xff0838, 0xfa5023, 0xffba43, 0xff0a24, 0xe50281, 0x7920ef, 0x016bff, 0x0daaff]
        let spread = smooth(t, 0.57, 0.97)
        guard spread > 0 else { return }
        for i in 0..<76 {
            let n = Double(i) - 37.5
            let x = n * (0.8 + 14 * spread)
            let band = i / 10
            let c = colors[i % 6 == 0 ? (band + 2) % colors.count : band]
            let intensity = 0.55 + 0.42 * sin(Double(i) * 39.7)
            let strength = smooth(t, 0.57, 0.74) * intensity
            let beam = [CGPoint(x: x, y: -560), CGPoint(x: x, y: 560)]
            line(beam, 15, c, strength * 0.21)
            line(beam, 1 + 5 * intensity, c, strength)
        }
    }

    private mutating func comet(_ t: Double, _ hasLogo: Bool) {
        glow(15, 100, 610, 0x05499b, 0.89)
        glow(55, -92, 230, 0x008398, 0.42)
        let p = smooth(t, 0.14, 0.71)
        let tail = 1 - smooth(t, 0.62, 0.83)
        // The image already contains its arch. Trace it with light instead of adding another.
        if hasLogo {
            let tip = CGPoint(x: -61 + 143 * p, y: -26 - 160 * p * (1 - p) + 25 * p)
            spark(tip, 14 * tail, 0x5cfaff)
            wipe = 0.30 + 0.71 * p + 0.19 * smooth(t, 0.59, 0.73)
            return
        }
        func point(_ u: Double) -> CGPoint {
            CGPoint(x: -136 + 257 * u, y: -36 - 205 * u * (1 - u) + 16 * u)
        }
        for i in 0..<24 {
            let v = Double(i) / 24
            let path = [point(p * v), point(p * (v + 1.0 / 24))]
            line(path, 5, 0x3afaff, 0.16 * tail * v)
            line(path, 1.8, 0xadffff, tail * v)
        }
        spark(point(p), 12 * tail, 0x5cfaff)
        wipe = 1.2 * smooth(t, 0.18, 0.67)
    }

    private mutating func iris(_ t: Double) {
        glow(-68, -67, 355, 0x5d20c8, 0.65)
        glow(92, 65, 320, 0x0033aa, 0.78)
        for i in 0..<5 {
            let p = smooth(t, 0.05 + Double(i) * 0.055, 0.72 + Double(i) * 0.053)
            let r = 26 + 340 * p
            let circle = arc(r, 0, 2 * .pi)
            line(circle, 34, 0x8b67ff, 0.12 * (1 - p))
            line(circle, 2, 0xbdaaff, 0.52 * (1 - p))
        }
        scale = 0.36 + 0.64 * smooth(t, 0.11, 0.56)
    }

    private mutating func prism(_ t: Double) {
        let x = -150 + 300 * smooth(t, 0.12, 0.72)
        let a = smooth(t, 0.09, 0.28) * (1 - smooth(t, 0.48, 0.83))
        glow(x - 28, -14, 143, 0x5f6eff, 0.53 * a)
        glow(x + 28, 14, 130, 0xff7d97, 0.44 * a)
        glow(x, 0, 98, 0xc0faff, 0.83 * a)
        glow(0, 0, 180, 0x58637f, 0.24)
        wipe = 1.2 * smooth(t, 0.12, 0.72)
        scale = 1.14 - 0.14 * smooth(t, 0.1, 0.8)
    }

    private mutating func smile(_ t: Double, _ hasLogo: Bool) {
        glow(0, 85, 510, 0x0062bc, 0.92)
        glow(0, 45, 170, 0x009bff, 0.5)
        let p = smooth(t, 0.27, 0.64)
        let a = 1 - smooth(t, 0.63, 0.84)
        if hasLogo {
            // Reveal the word first, then the smile in the bottom of the image.
            wipe = 1.2 * smooth(t, 0.11, 0.39)
            lowerWipe = 0.23 + 0.97 * p
            let tip = CGPoint(x: -58 + 117 * p, y: 8 + 87 * p * (1 - p) + 4 * p)
            spark(tip, 12 * a * smooth(t, 0.27, 0.37), 0x41ccff)
            return
        }
        let curve = (0...42).map { i -> CGPoint in
            let u = p * Double(i) / 42
            return CGPoint(x: -117 + 234 * u, y: 29 + 134 * u * (1 - u) - 7 * u)
        }
        guard p > 0 else { return }
        line(curve, 9, 0x00caff, 0.2 * a)
        line(curve, 3, 0x3fdfff, a)
        let tip = curve[42]
        line([CGPoint(x: tip.x - 12, y: tip.y - 1), tip, CGPoint(x: tip.x - 2, y: tip.y + 12)],
             3, 0x73eeff, p * a)
        spark(tip, 8 * p * a, 0x41ccff)
        scale = 0.84 + 0.16 * smooth(t, 0.15, 0.51)
    }

    private mutating func stars(_ t: Double) {
        glow(0, -30, 600, 0x004dfb, 0.86)
        glow(0, 72, 188, 0x278bff, 0.6)
        scale = 0.76 + 0.12 * smooth(t, 0.1, 0.72)
        for i in 0..<17 {
            let u = Double(i) / 16
            let p = smooth(t, 0.1 + u * 0.36, 0.36 + u * 0.36)
            let angle = Double.pi * (1.04 + 0.92 * u) - 0.21 * (1 - p)
            let r = 120 + 125 * (1 - p)
            let x = r * cos(angle), y = r * sin(angle) + 21
            let star = (0..<10).map { j -> CGPoint in
                let s = j.isMultiple(of: 2) ? 6.0 : 2.65
                let theta = Double(j) * .pi / 5 - .pi / 2
                return CGPoint(x: x + s * cos(theta), y: y + s * sin(theta))
            }
            lights.append(.path(star, 0, 0xffffff, p))
            glow(x, y, 20, 0xbdedff, 1.8 * p * (1 - p))
        }
    }

    private mutating func pulse(_ t: Double) {
        glow(0, 0, 380, 0x007140, 0.48)
        let p = smooth(t, 0.1, 0.6)
        for side in [-1.0, 1.0] {
            for i in 0..<7 {
                let q = smooth(t, 0.1 + 0.026 * Double(i), 0.53 + 0.04 * Double(i))
                let x = side * (4 + 250 * q)
                let h = 35 + 470 * q
                line([CGPoint(x: x, y: -h), CGPoint(x: x, y: h)], 5 + 22 * q, ink, (1 - q) * 0.48)
                glow(x, 0, 120, ink, 0.21 * (1 - q))
            }
        }
        alpha = p
        scale = 0.65 + 0.35 * p
    }

    private mutating func gold(_ t: Double) {
        glow(0, 0, 320, 0x975611, 0.47)
        for i in 0..<3 {
            let p = smooth(t, 0.11 + 0.06 * Double(i), 0.61 + 0.08 * Double(i))
            let r = 115.0 + 8 * Double(i)
            let start = -Double.pi / 2 + Double(i) * 2.1
            let ring = arc(r, start, (i == 1 ? -1 : 1) * p * 2 * .pi)
            line(ring, i == 1 ? 4 : 1, ink, 0.76 * p)
            if let end = ring.last { spark(end, 29 * p * (1 - p), 0xffba4b) }
        }
        scale = 0.79
        wipe = 1.2 * smooth(t, 0.19, 0.63)
    }

    private func arc(_ radius: Double, _ start: Double, _ sweep: Double) -> [CGPoint] {
        (0...100).map { i in
            let a = start + sweep * Double(i) / 100
            return CGPoint(x: radius * cos(a), y: radius * sin(a))
        }
    }
}

private extension Color {
    init(introRGB value: Int) {
        self.init(red: Double((value >> 16) & 255) / 255,
                  green: Double((value >> 8) & 255) / 255,
                  blue: Double(value & 255) / 255)
    }
}

private extension IntroScene {
    func paint(in context: inout GraphicsContext) {
        for light in lights {
            switch light {
            case let .glow(center, r, rgb, alpha):
                let bounds = CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
                let color = Color(introRGB: rgb)
                let gradient = Gradient(colors: [color.opacity(alpha), color.opacity(0)])
                context.fill(Path(ellipseIn: bounds), with: .radialGradient(gradient, center: center,
                                                                            startRadius: 0, endRadius: r))
            case let .path(points, width, rgb, alpha):
                var path = Path()
                path.addLines(points)
                let color = Color(introRGB: rgb).opacity(alpha)
                if width == 0 {
                    path.closeSubpath()
                    context.fill(path, with: .color(color))
                } else {
                    let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
                    context.stroke(path, with: .color(color), style: style)
                }
            }
        }
    }
}
