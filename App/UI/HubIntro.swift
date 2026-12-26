import SwiftUI

/// The wide logos of the services, white on nothing, ready before they are needed.
@MainActor
final class HubMarks: ObservableObject {
    static let shared = HubMarks()
    @Published private(set) var images: [String: UIImage] = [:]
    private var asked = false

    private static let places: [String: (path: String, name: String)] = [
        "netflix": ("network/213", "Netflix"), "disney": ("network/2739", "Disney"), "hbo": ("network/3186", "HBO"),
        "apple": ("network/2552", "Apple"), "prime": ("network/1024", "Prime"), "paramount": ("network/4330", "Paramount"),
        "hulu": ("network/453", "Hulu"), "mgm": ("network/6219", "MGM"),
    ]

    func load() async {
        guard !asked else { return }
        asked = true
        for h in Hub.all {
            guard let place = Self.places[h.id],
                  let url = await Taste.shared.brandLogo(Hub.Brand(id: h.id, title: h.title, logo: place)),
                  let image = await Pictures.shared.load(url) else { continue }
            images[h.id] = image
        }
        if images.isEmpty { asked = false }         // no net: another time
    }
}

/// A second and a half between one service and another: its logo comes in, each service with a movement of its own,
/// while its shelves are loading behind. A tap skips it.
struct HubIntro: View {
    let hub: Hub
    let done: () -> Void

    @ObservedObject private var marks = HubMarks.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start = Date()

    private static let length = 1.55

    var body: some View {
        TimelineView(.animation) { clock in
            let t = min(1, max(0, clock.date.timeIntervalSince(start) / Self.length))
            ZStack {
                Color.black
                RadialGradient(colors: [hub.tint, hub.tint.opacity(0.25), .black], center: .center, startRadius: 10, endRadius: 460)
                    .opacity(Self.ease(t, 0, 0.3))
                if !still { Canvas { ctx, size in draw(&ctx, size, t) } }
                logo(t)
            }
            .opacity(1 - Self.ease(t, 0.8, 1))
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: done)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
        .task {
            try? await Task.sleep(nanoseconds: UInt64(Self.length * 1_000_000_000))
            if !Task.isCancelled { done() }
        }
    }

    // MARK: the logo

    private struct Pose {
        var scale: CGFloat = 1, opacity = 1.0, blur: CGFloat = 0, shift: CGFloat = 0
        var shown: CGFloat = 1          // how much of it is uncovered, from the left
    }

    private func pose(_ t: Double) -> Pose {
        let inn = Self.ease(t, 0.02, 0.32)
        if still { return Pose(opacity: inn) }
        switch hub.id {
        case "netflix":                 // comes near, and then we go through it
            let through = Self.ease(t, 0.6, 1)
            return Pose(scale: 0.8 + 0.2 * inn + 5 * through * through, opacity: inn * (1 - Self.ease(t, 0.74, 0.92)))
        case "disney":                  // uncovered as the light passes over it
            return Pose(scale: 0.96 + 0.04 * Self.ease(t, 0, 0.8), shown: Self.ease(t, 0.12, 0.55))
        case "hbo":                     // comes into focus
            return Pose(scale: 1.14 - 0.14 * inn, opacity: inn, blur: 22 * (1 - Self.ease(t, 0.05, 0.42)))
        case "apple":                   // quiet
            return Pose(scale: 0.94 + 0.06 * Self.ease(t, 0, 0.9), opacity: Self.ease(t, 0.05, 0.4))
        case "prime":                   // rises from the horizon
            return Pose(opacity: Self.ease(t, 0.15, 0.4), shift: 46 * (1 - Self.ease(t, 0.15, 0.5)))
        case "paramount":
            return Pose(scale: 1.35 - 0.35 * Self.ease(t, 0.1, 0.5), opacity: Self.ease(t, 0.1, 0.4))
        case "hulu":                    // a small jump
            return Pose(scale: Self.spring(t, 0.08, 0.5), opacity: Self.ease(t, 0.08, 0.16))
        default:
            return Pose(scale: 0.88 + 0.12 * inn, opacity: inn, blur: 8 * (1 - inn))
        }
    }

    @ViewBuilder private func logo(_ t: Double) -> some View {
        let p = pose(t)
        Group {
            if let image = marks.images[hub.id] {
                Image(uiImage: image).renderingMode(.template).resizable().aspectRatio(contentMode: .fit)
                    .foregroundStyle(hub.id == "netflix" ? Color(red: 0.9, green: 0.04, blue: 0.08) : .white)
                    .overlay {
                        // A band of light passes inside the letters.
                        if !still {
                            LinearGradient(colors: hub.id == "apple" ? [.clear, .orange, .pink, .purple, .cyan, .clear] : [.clear, .white.opacity(0.85), .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: hub.id == "apple" ? 260 : 90)
                                .offset(x: -300 + 600 * Self.ease(t, 0.35, 0.8))
                                .mask { Image(uiImage: image).resizable().aspectRatio(contentMode: .fit).frame(width: 220, height: 110) }
                        }
                    }
                    .frame(width: 220, height: 110)
            } else {
                Text(hub.title).font(.system(size: 42, weight: .heavy)).foregroundStyle(.white).frame(width: 300, height: 110)
            }
        }
        .mask(alignment: .leading) {
            // As wide as is uncovered so far, with a soft edge.
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: max(0, p.shown * 1.15 - 0.15)),
                                   .init(color: p.shown >= 1 ? .black : .clear, location: min(1, max(0.001, p.shown * 1.15)))],
                           startPoint: .leading, endPoint: .trailing)
        }
        .scaleEffect(p.scale)
        .blur(radius: p.blur)
        .opacity(p.opacity)
        .offset(y: p.shift)
    }

    // MARK: what moves around it

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        switch hub.id {
        case "netflix":         // threads of light run past
            let out = Self.ease(t, 0.5, 1)
            guard out > 0 else { return }
            for i in 0..<34 {
                let side = Double(i) - 16.5
                let x = c.x + CGFloat(side * (4 + 26 * out) * (1 + out))
                let w = CGFloat(1.5 + 7 * out * Self.dice(i))
                let shade = 0.35 + 0.65 * Self.dice(i + 50)
                ctx.fill(Path(CGRect(x: x, y: 0, width: w, height: size.height)),
                         with: .linearGradient(Gradient(colors: [.clear, Color(red: 0.95 * shade, green: 0.05, blue: 0.1 + 0.2 * Self.dice(i + 9)), .clear]),
                                               startPoint: CGPoint(x: x, y: c.y - size.height * 0.5 * out), endPoint: CGPoint(x: x, y: c.y + size.height * 0.5 * out)))
            }
        case "disney":          // a light passes over, and leaves dust
            let go = Self.ease(t, 0.05, 0.62)
            func at(_ u: Double) -> CGPoint {
                let a = Double.pi * (1.06 - 1.12 * u)
                return CGPoint(x: c.x + CGFloat(cos(a)) * 165, y: c.y + 26 - CGFloat(sin(a)) * 112)
            }
            var trail = Path()
            let from = max(0, go - 0.55)
            for i in 0...40 {
                let p = at(from + (go - from) * Double(i) / 40)
                if i == 0 { trail.move(to: p) } else { trail.addLine(to: p) }
            }
            let fade = 1 - Self.ease(t, 0.55, 0.8)
            ctx.stroke(trail, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.9 * fade)]), startPoint: at(from), endPoint: at(go)),
                       style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            for i in 0..<46 {
                let born = Double(i) / 46
                guard born < go else { continue }
                let age = go - born, p = at(born), r = CGFloat(0.8 + 1.6 * Self.dice(i))
                let x = p.x + CGFloat((Self.dice(i + 7) - 0.5) * 34 * age), y = p.y + CGFloat(70 * age * age + 12 * Self.dice(i + 3) * age)
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(max(0, 0.95 - age * 1.3) * fade)))
            }
            glow(&ctx, at(go), 26, .white.opacity(0.9 * fade))
        case "hbo":             // grain that settles
            let noise = 1 - Self.ease(t, 0.12, 0.5)
            guard noise > 0 else { return }
            let frame = Int(t * 45)
            for i in 0..<420 {
                let x = CGFloat(Self.dice(i + frame * 131)) * size.width, y = CGFloat(Self.dice(i * 3 + frame * 57)) * size.height
                ctx.fill(Path(CGRect(x: x, y: y, width: 3 + 9 * Self.dice(i), height: 1.5)), with: .color(.white.opacity(0.32 * noise * Self.dice(i + 5))))
            }
        case "apple":
            glow(&ctx, c, 150 + 60 * Self.ease(t, 0.1, 0.8), .white.opacity(0.13 * Self.ease(t, 0.05, 0.4)))
        case "prime":           // a horizon opens under it
            let open = Self.ease(t, 0.02, 0.5)
            let y = c.y + 62, half = size.width * 0.46 * open
            let line = Path(CGRect(x: c.x - half, y: y, width: 2 * half, height: 1.6))
            ctx.fill(line, with: .linearGradient(Gradient(colors: [.clear, .cyan, .white, .cyan, .clear]),
                                                 startPoint: CGPoint(x: c.x - half, y: y), endPoint: CGPoint(x: c.x + half, y: y)))
            ctx.drawLayer { l in
                l.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: y)))
                glow(&l, CGPoint(x: c.x, y: y), 190 * open, .cyan.opacity(0.4 * open))
            }
        case "paramount":       // layers of blue rise from below
            for i in 0..<4 {
                let up = Self.ease(t, 0.04 * Double(i), 0.5 + 0.06 * Double(i))
                let top = size.height - CGFloat(up) * size.height * (0.36 - 0.07 * CGFloat(i))
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height))
                for k in 0...8 {
                    let x = size.width * CGFloat(k) / 8
                    p.addLine(to: CGPoint(x: x, y: top + CGFloat(Self.dice(i * 20 + k)) * 90))
                }
                p.addLine(to: CGPoint(x: size.width, y: size.height))
                p.closeSubpath()
                ctx.fill(p, with: .color(Color(red: 0.05, green: 0.25 + 0.1 * Double(i), blue: 0.75 + 0.06 * Double(i)).opacity(0.32)))
            }
        case "hulu":            // bars that beat and lie down
            let calm = 1 - Self.ease(t, 0.35, 0.72)
            for i in 0..<25 {
                let w = size.width / 25
                let beat = 0.35 + 0.65 * abs(sin(t * 13 + Double(i) * 0.7))
                let h = CGFloat(150 * calm * beat * Self.ease(t, 0, 0.15) * (0.4 + 0.6 * Self.dice(i)))
                let bar = CGRect(x: CGFloat(i) * w + w * 0.22, y: c.y + 190 - h / 2, width: w * 0.56, height: max(2, h))
                ctx.fill(Path(roundedRect: bar, cornerRadius: w * 0.28), with: .color(Color(red: 0.11, green: 0.91, blue: 0.51).opacity(0.75 * calm + 0.05)))
            }
        default:                // golden rings
            for i in 0..<4 {
                let g = Self.ease(t, 0.08 * Double(i), 0.6 + 0.08 * Double(i)), r = CGFloat(60 + 260 * g)
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                           with: .color(Color(red: 0.93, green: 0.76, blue: 0.36).opacity(0.7 * (1 - g))), lineWidth: 2)
            }
        }
    }

    private func glow(_ ctx: inout GraphicsContext, _ p: CGPoint, _ r: CGFloat, _ color: Color) {
        guard r > 0 else { return }
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                 with: .radialGradient(Gradient(colors: [color, .clear]), center: p, startRadius: 0, endRadius: r))
    }

    /// 0 before a, 1 after b, soft at both ends.
    private static func ease(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(1, max(0, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
    }
    private static func spring(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = max(0, (t - a) / (b - a))
        return x >= 2 ? 1 : 1 - exp(-5 * x) * cos(9 * x)
    }
    /// The same "random" number for the same place, every time.
    private static func dice(_ i: Int) -> Double {
        let v = sin(Double(i) * 12.9898 + 4.1) * 43758.5453
        return v - v.rounded(.down)
    }
}
