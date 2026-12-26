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
    @State private var beat = 0             // felt when the logo has arrived

    private static let length = 1.6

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
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.8), trigger: beat)
        .task {
            try? await Task.sleep(nanoseconds: UInt64(Self.length * 0.42 * 1_000_000_000))
            guard !Task.isCancelled else { return }
            beat += 1
            try? await Task.sleep(nanoseconds: UInt64(Self.length * 0.58 * 1_000_000_000))
            if !Task.isCancelled { done() }
        }
    }

    // MARK: the logo

    private struct Pose {
        var scale: CGFloat = 1, opacity = 1.0, blur: CGFloat = 0, shift: CGFloat = 0
    }

    private func pose(_ t: Double) -> Pose {
        let inn = Self.ease(t, 0.02, 0.32)
        if still { return Pose(opacity: inn) }
        switch hub.id {
        case "netflix":                 // revealed from the middle as the curtain opens
            return Pose(scale: 1.08 - 0.08 * Self.ease(t, 0.1, 0.7), opacity: Self.ease(t, 0.2, 0.45))
        case "disney":                  // floats up, light as a lantern
            return Pose(scale: 0.92 + 0.08 * Self.ease(t, 0, 0.7), opacity: Self.ease(t, 0.1, 0.42), shift: 30 * (1 - Self.ease(t, 0, 0.7)))
        case "hbo":                     // comes into focus out of the ripples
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
        .scaleEffect(p.scale)
        .blur(radius: p.blur)
        .opacity(p.opacity)
        .offset(y: p.shift)
    }

    // MARK: what moves around it

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        switch hub.id {
        case "netflix":         // a red velvet curtain opens to both sides
            let open = Self.ease(t, 0.12, 0.75)
            let folds = 9, w = size.width / 2 / CGFloat(folds)
            for side in [-1.0, 1.0] {
                for i in 0..<folds {
                    let near = CGFloat(i) * w * CGFloat(1 - 0.75 * open) + CGFloat(open) * size.width * 0.56
                    let x = c.x + CGFloat(side) * near - (side < 0 ? w : 0)
                    let sway = CGFloat(sin(t * 7 + Double(i))) * 3 * CGFloat(open)
                    let fold = CGRect(x: x + sway, y: 0, width: w + 1, height: size.height)
                    ctx.fill(Path(fold), with: .linearGradient(Gradient(colors: [Color(red: 0.2, green: 0, blue: 0.02), Color(red: 0.62, green: 0.03, blue: 0.07), Color(red: 0.2, green: 0, blue: 0.02)]),
                                                               startPoint: CGPoint(x: fold.minX, y: 0), endPoint: CGPoint(x: fold.maxX, y: 0)))
                }
            }
            glow(&ctx, c, 170 * open, .white.opacity(0.14 * open))
        case "disney":          // paper lanterns drift up in a night sky
            for i in 0..<16 {
                let depth = 0.35 + 0.65 * Self.dice(i), r = CGFloat(5 + 11 * depth)
                let x = CGFloat(Self.dice(i + 20)) * size.width + CGFloat(sin(t * 4 + Double(i))) * 8
                let y = size.height * CGFloat(0.35 + 0.8 * Self.dice(i + 40)) - CGFloat(t * depth) * 260
                let light = Self.ease(t, 0, 0.3)
                glow(&ctx, CGPoint(x: x, y: y), r * 4, Color(red: 1, green: 0.72, blue: 0.35).opacity(0.3 * light * depth))
                ctx.fill(Path(roundedRect: CGRect(x: x - r * 0.7, y: y - r, width: r * 1.4, height: r * 2), cornerRadius: r * 0.45),
                         with: .color(Color(red: 1, green: 0.82, blue: 0.5).opacity(0.85 * light * depth)))
            }
        case "hbo":             // violet ripples close in on the middle
            for i in 0..<6 {
                let g = Self.ease(t, 0.05 * Double(i), 0.45 + 0.05 * Double(i)), r = CGFloat(420 - 330 * g + 14 * Double(i))
                ctx.stroke(Path(roundedRect: CGRect(x: c.x - r, y: c.y - r * 0.6, width: 2 * r, height: r * 1.2), cornerRadius: r * 0.6),
                           with: .color(Color(red: 0.66, green: 0.42, blue: 1).opacity(0.65 * g * (1 - Self.ease(t, 0.5, 0.8)))), lineWidth: 1.6)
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
        case "paramount":       // blue waves of light roll by
            for i in 0..<5 {
                let on = Self.ease(t, 0.04 * Double(i), 0.4 + 0.05 * Double(i))
                var p = Path()
                for k in 0...48 {
                    let u = Double(k) / 48
                    let y = c.y + CGFloat(sin(u * 6 + t * 5 + Double(i) * 0.8)) * CGFloat(26 + 16 * i) + CGFloat(i - 2) * 34
                    let q = CGPoint(x: size.width * CGFloat(u), y: y)
                    if k == 0 { p.move(to: q) } else { p.addLine(to: q) }
                }
                ctx.stroke(p, with: .color(Color(red: 0.25, green: 0.5 + 0.08 * Double(i), blue: 1).opacity(0.5 * on)), lineWidth: 2)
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
