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
        "peacock": ("network/3353", "Peacock"),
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
    @Environment(\.scenePhase) private var phase
    @State private var presenting = false
    @State private var finished = false
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            if presenting {
                if let player {
                    IntroPlayback(player: player, done: finish)
                        .ignoresSafeArea()
                } else {
                    DrawnHubIntro(hub: hub, icon: icon, from: from, done: finish)
                }
            }
        }
        .allowsHitTesting(presenting && !finished)
        .onAppear {
            guard !presenting, !finished else { return }
            // On return, keep the service row's own transition. No overlay or delay.
            guard IntroSession.shared.claim(hub.id), phase == .active else {
                finish()
                return
            }
            if !still, let name = IntroSession.movie(for: hub.id),
               let url = Bundle.main.url(forResource: name, withExtension: "mp4") {
                let clip = AVPlayer(url: url)
                clip.allowsExternalPlayback = false
                player = clip
            }
            presenting = true
        }
        .onChange(of: phase) { _, next in
            if next != .active { finish() }
        }
        .onChange(of: still) { _, reduced in
            if reduced && player != nil { finish() }
        }
        .onDisappear { player?.pause() }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        player?.pause()
        done()
    }
}

import AVFoundation
import Combine

// Process lifetime, independent of which discovery sheet or tab is showing.
// Claim on entry so skipping or interrupting a clip also counts as a visit.
@MainActor
private final class IntroSession {
    static let shared = IntroSession()
    private var seen = Set<String>()

    func claim(_ id: String) -> Bool {
        seen.insert(id).inserted
    }

    static func movie(for id: String) -> String? {
        switch id {
        case "netflix": return "Netflix-Folds"
        case "apple": return "Apple-TV-Smooth"
        case "hulu": return "Hulu-Originals"
        case "disney": return "Disney-Plus"
        case "hbo": return "HBO-Max"
        case "paramount": return "Paramount-Plus"
        case "prime": return "Prime-Video"
        case "mgm": return "MGM-Plus"
        case "peacock": return "Peacock"
        default: return nil
        }
    }
}

private struct IntroPlayback: View {
    let player: AVPlayer
    let done: () -> Void

    var body: some View {
        // A plain button also makes skipping available to VoiceOver.
        Button(action: done) {
            Group {
                // They were made for a phone. On an iPad they stand in the middle and fade into the dark at the sides.
                if Pad.on {
                    IntroMovie(player: player).aspectRatio(0.72, contentMode: .fit)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                             startPoint: .leading, endPoint: .trailing))
                } else { IntroMovie(player: player) }
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("דילוג על הפתיח")
        .onReceive(ended) { _ in done() }
        .task {
            guard !Task.isCancelled else { return }
            player.play()
            // A failed local decoder must never block the service page.
            do { try await Task.sleep(for: .seconds(7)) } catch { return }
            if !Task.isCancelled { done() }
        }
    }

    // AVFoundation can deliver these off the main thread. Only the current
    // item should ever dismiss its overlay, and the UI callback runs on main.
    private var ended: AnyPublisher<Notification, Never> {
        let center = NotificationCenter.default
        let item = player.currentItem
        return center.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .merge(with: center.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item))
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }
}

private struct IntroMovie: UIViewRepresentable {
    let player: AVPlayer

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.backgroundColor = .black
        let layer = view.layer as? AVPlayerLayer
        layer?.videoGravity = .resizeAspectFill
        layer?.player = player
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}

    static func dismantleUIView(_ view: Surface, coordinator: ()) {
        let layer = view.layer as? AVPlayerLayer
        layer?.player?.pause()
        layer?.player = nil
    }
}

private struct DrawnHubIntro: View {
    let hub: Hub
    let icon: URL?
    let from: CGRect?
    let done: () -> Void

    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start: Date?
    @State private var image: UIImage?
    @State private var finished = false
    @State private var beat = 0

    @State private var layout = LogoLayout()

    private var duration: Double {
        if still { return 0.34 }
        switch hub.id {
        case "netflix": return 3.1
        case "apple": return 2.35
        default: return 1.65
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let page = geometry.frame(in: .global)
            TimelineView(.animation(paused: finished)) { clock in
                let elapsed = start.map { clock.date.timeIntervalSince($0) } ?? 0
                let t = min(1, max(0, elapsed / duration))
                let grow = still || from == nil ? 1 : 1 - pow(1 - min(1, elapsed / 0.41), 3)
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
            layout = still ? LogoLayout() : LogoLayout(hub.id, image: image)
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
        let scene = IntroScene(hub.id, t, still, hasLogo: image != nil, layout: layout)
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

    private var template: some View {
        Group {
            if let image {
                Image(uiImage: image).renderingMode(.template).resizable().scaledToFit()
            } else if hub.id == "apple" {
                HStack(spacing: 6) {
                    Image(systemName: "apple.logo")
                    Text("tv")
                }.font(.system(size: 82, weight: .semibold))
            } else {
                Text(hub.title).font(.system(size: 44, weight: .heavy))
                    .minimumScaleFactor(0.55).lineLimit(1)
            }
        }
        .frame(width: 224, height: 112)
    }

    @ViewBuilder private func mark(_ scene: IntroScene) -> some View {
        if !scene.panes.isEmpty {
            ZStack {
                ForEach(scene.panes.indices, id: \.self) { index in
                    pane(scene.panes[index])
                }
            }
            .frame(width: 224, height: 112)
        } else {
            template.foregroundStyle(Color(introRGB: scene.ink))
                .mask {
                    if let lower = scene.lowerWipe {
                        VStack(spacing: 0) {
                            reveal(scene.wipe).frame(height: layout.split)
                            reveal(lower).frame(height: 112 - layout.split)
                        }
                    } else {
                        reveal(scene.wipe)
                    }
                }
        }
    }

    private func pane(_ pane: IntroScene.Pane) -> some View {
        let gradient = LinearGradient(colors: pane.colors.map { Color(introRGB: $0) },
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
        return template.foregroundStyle(gradient)
            .mask(alignment: .leading) {
                Rectangle().frame(width: 224 * pane.width).offset(x: 224 * pane.left)
            }
            .rotation3DEffect(.degrees(pane.angle), axis: (x: 0, y: 1, z: 0),
                              anchor: UnitPoint(x: pane.left + pane.width / 2, y: 0.5), perspective: 0.65)
            .offset(x: pane.offset)
            .opacity(pane.opacity)
            .blendMode(.plusLighter)
    }

    private func reveal(_ edge: Double) -> some View {
        LinearGradient(colors: [.white, .clear], startPoint: UnitPoint(x: edge - 0.16, y: 0),
                       endPoint: UnitPoint(x: edge, y: 0))
    }
}

// Measure the same template used by scaledToFit once, before starting the clock.
private extension LogoLayout {
    init(_ id: String, image: UIImage?) {
        self.init()
        guard ["apple", "disney", "prime"].contains(id), let cg = image?.cgImage,
              cg.width > 0, cg.height > 0 else { return }
        let w = 360
        let h = Int((Double(w * cg.height) / Double(cg.width)).rounded())
        guard (32...360).contains(h) else { return }
        var pixels = [UInt8](repeating: 0, count: 4 * w * h)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: 4 * w, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: info) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        if rendered {
            let alpha = stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
            self = LogoLayout(id, alpha, w, h)
        }
    }
}

private struct LogoLayout {
    var track: [CGPoint] = []
    var split = 62.0
    var slices = [0.0...1.0]

    init() {}

    init(_ id: String, _ pixels: [UInt8], _ w: Int, _ h: Int) {
        let fit = min(224.0 / Double(w), 112.0 / Double(h))
        func covered(_ x: Int, _ y: Int) -> Bool { pixels[y * w + x] > 48 }
        if id == "apple" {
            // Only separate the glyphs where the artwork has genuine clear space.
            var groups: [ClosedRange<Double>] = []
            var start: Int?
            for x in 0...w {
                if x < w && (0..<h).contains(where: { covered(x, $0) }) {
                    if start == nil { start = x }
                } else if let first = start {
                    let lo = 0.5 + Double(first - w / 2 - 1) * fit / 224
                    let hi = 0.5 + Double(x - w / 2 + 1) * fit / 224
                    groups.append(max(0, lo)...min(1, hi))
                    start = nil
                }
            }
            if (2...4).contains(groups.count) { slices = groups }
            return
        }

        // Follow the connected stroke from the crown outwards. At the arrow,
        // stay on the smile instead of jumping to the separate arrowhead.
        let top = id == "disney"
        let mid = w / 2
        let rows = top ? Array(0..<h) : Array((0..<h).reversed())
        guard let seed = rows.first(where: { covered(mid, $0) }) else { return }
        func walk(_ step: Int) -> [CGPoint] {
            var result: [CGPoint] = []
            var y = seed
            var x = mid
            while (0..<w).contains(x) {
                let reach = max(3, w / 55)
                let range = max(0, y - reach)...min(h - 1, y + reach)
                guard let pixel = range.filter({ covered(x, $0) }).min(by: { abs($0-y) < abs($1-y) }) else { break }
                var lo = pixel, hi = pixel
                while lo > 0 && covered(x, lo - 1) { lo -= 1 }
                while hi + 1 < h && covered(x, hi + 1) { hi += 1 }
                guard hi - lo < h / 4 else { break }
                y = (lo + hi) / 2
                let px = (Double(x) + 0.5 - Double(w) / 2) * fit
                let py = (Double(lo + hi + 1 - h) / 2) * fit
                result.append(CGPoint(x: px, y: py))
                x += step
            }
            return result
        }
        let left = walk(-1), right = walk(1)
        guard let first = left.last, let last = right.last, let center = left.first,
              last.x - first.x > 55 else { return }
        let sign = top ? 1.0 : -1.0
        guard (first.y - center.y) * sign > 4, (last.y - center.y) * sign > 4 else { return }
        track = Array(left.reversed()) + right.dropFirst()
        if !top {
            let gap = (h / 3...2 * h / 3).reversed().first { row in
                !(w / 5...4 * w / 5).contains { covered($0, row) }
            }
            split = 56 + (Double(gap ?? h / 2) - Double(h) / 2) * fit
        }
    }

    func point(_ fraction: Double) -> CGPoint? {
        guard track.count > 1 else { return nil }
        let x = min(1, max(0, fraction)) * Double(track.count - 1)
        let i = min(Int(x), track.count - 2)
        let a = track[i], b = track[i + 1]
        let u = x - Double(i)
        return CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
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
        case shade([CGPoint], CGPoint, CGPoint, [Int], Double)
        case path([CGPoint], Double, Int, Double)
    }

    var panes: [Pane] = []
    var lights: [Light] = []
    var ink = 0xffffff
    var alpha = 1.0
    var scale = 1.0
    var wipe = 1.2
    var lowerWipe: Double?

    init(_ id: String, _ t: Double, _ still: Bool, hasLogo: Bool, layout: LogoLayout) {
        if id == "hulu" { ink = 0x1ce783 }
        if id == "mgm" { ink = 0xffdb8e }
        if still {
            if id == "netflix" { ink = 0xff1625 }
            return
        }
        alpha = smooth(t, 0.18, 0.44)
        switch id {
        case "netflix": ribbons(t)
        case "disney": comet(t, hasLogo, layout)
        case "hbo": iris(t)
        case "apple": glass(t, layout)
        case "prime": smile(t, hasLogo, layout)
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

    // A folded ribbon. The back faces darken where they pass underneath the
    // diagonal. The bottom edge follows a shallow curve across all three faces.
    private mutating func ribbons(_ t: Double) {
        alpha = 0
        let zoom = pow(smooth(t, 0.34, 0.57), 2.7)
        let z = 1 + 12 * zoom
        let opacity = 1 - smooth(t, 0.49, 0.59)
        let focus = 26 * smooth(t, 0.35, 0.55)
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: (x + focus) * z, y: y * z)
        }
        func base(_ x: Double) -> Double { 68 + 4 * x * x / 1681 }
        let rise = smooth(t, 0.045, 0.19)
        let fold = smooth(t, 0.135, 0.29)
        let finish = smooth(t, 0.235, 0.37)
        if opacity > 0 {
            for face in [0, 1, 2] {
                let diagonal = face == 2
                let p = [rise, finish, fold][face]
                guard p > 0 else { continue }
                let x = face == 1 ? 15.0 : -41.0
                func edge(_ u: Double, _ progress: Double) -> CGPoint {
                    let a = x + 26 * u
                    let b = diagonal ? a + 56 : a
                    let y = diagonal ? -72 + (base(b) + 72) * progress : base(a) - (base(a) + 72) * progress
                    return point(a + (b - a) * progress, y)
                }
                let top = (0...10).map { edge(Double($0) / 10, 0) }
                let bottom = (0...10).map { edge(1 - Double($0) / 10, p) }
                let colors: [Int]
                let start: CGPoint, end: CGPoint
                if diagonal {
                    colors = [0xf8111d, 0xe80612, 0xef0613, 0xe10711, 0xfe1620]
                    start = point(-13, 0)
                    end = point(9.4, -8.8)
                } else {
                    colors = [0xb1060f, 0xb20710, 0xb0060f, 0xa8050d, 0x8e050b, 0x590307, 0x210003]
                    let side = face == 0 ? -1.0 : 1.0
                    start = point(51 * side, -15 * side)
                    end = point(10 * side, -6 * side)
                }
                lights.append(.shade(top + bottom, start, end, colors, opacity))
                // Fine filaments catch different amounts of light as the camera approaches.
                for i in 0..<32 {
                    let u = (Double(i) + 0.5) / 32
                    let noise = sin(Double(i) * 71.31)
                    let shine = (0.065 + 0.12 * zoom) * abs(noise) * opacity
                    line([edge(u, 0), edge(u, p)], (0.26 + 0.17 * noise) * z,
                         noise > 0 ? 0xff8577 : 0x300000, shine)
                }
            }
        }

        // Light develops inside the red upright, then separates into irregular
        // groups at different depths. Hold the spectrum before the final drift.
        let open = smooth(t, 0.455, 0.66)
        guard open > 0 else { return }
        let drift = smooth(t, 0.60, 1)
        let colors = [0x5123fa, 0x126cff, 0xff3759, 0xff9628, 0xffce73, 0xf52909,
                      0xef0018, 0xe60049, 0x9c16b6, 0x0064ff, 0x25cbff, 0x195aff, 0xc327da]
        for i in 0..<117 {
            let n = Double(i - 58)
            let seed = Double(i) * 45.83
            let depth = 0.5 + 0.5 * sin(seed * 0.72)
            let lane = n + 1.5 * sin(n * 0.42) + 0.39 * cos(seed)
            let x = lane * (0.36 + 3.6 * open + drift * (1.85 + depth))
            let y = 640.0
            let color = colors[i / 9]
            let intensity = pow(0.5 + 0.5 * sin(seed), 2)
            let strength = smooth(t, 0.455 + 0.06 * depth, 0.60 + 0.05 * depth)
            let a = strength * (0.18 + 0.82 * intensity)
            let beam = [CGPoint(x: x, y: -y), CGPoint(x: x, y: y)]
            let width = (0.4 + 4.2 * depth * depth) * (0.45 + open)
            line(beam, width * 5, color, 0.09 * a)
            line(beam, width * 2, color, 0.22 * a)
            line(beam, width, color, a)
            if intensity > 0.8 { line(beam, 0.65, 0xfff4eb, 0.68 * a) }
        }
    }

    private mutating func comet(_ t: Double, _ hasLogo: Bool, _ layout: LogoLayout) {
        glow(15, 100, 610, 0x05499b, 0.89)
        glow(55, -92, 230, 0x008398, 0.42)
        let p = smooth(t, 0.14, 0.71)
        let tail = 1 - smooth(t, 0.62, 0.83)
        // The image already contains its arch. Trace it with light instead of adding another.
        if hasLogo {
            wipe = 0.30 + 0.71 * p + 0.19 * smooth(t, 0.59, 0.73)
            if let tip = layout.point(p) {
                wipe = max(wipe, 0.60 + tip.x / 224)
                spark(tip, 13 * tail * smooth(t, 0.14, 0.21), 0x5cfaff)
            }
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

    struct Pane {
        let left, width, angle, offset, opacity: Double
        let colors: [Int]
    }

    // Successive glass silhouettes turn on the same spindle for each glyph.
    // Their edges fan out in colour and register as one white logo at rest.
    private mutating func glass(_ t: Double, _ layout: LogoLayout) {
        let palettes = [
            [0x09f09e, 0xa2ef3e, 0xff9224], [0x20c8ff, 0x078bff, 0x7323ff],
            [0xff7c11, 0xff2c07, 0xcf0826], [0xfd186c, 0x9b0fff, 0x1849ff],
            [0x035fff, 0x1bf6ff, 0x20de81], [0xffef5e, 0xff4a1a, 0xf01587],
            [0xffffff, 0xffffff, 0xffffff]
        ]
        alpha = smooth(t, 0.055, 0.21)
        scale = 1.23 - 0.23 * smooth(t, 0.09, 0.76)
        for (index, bounds) in layout.slices.enumerated() {
            let delay = Double(index) * 0.041
            let energy = smooth(t, 0.06 + delay, 0.27 + delay) * (1 - smooth(t, 0.42 + delay, 0.68 + delay))
            let center = 112 * (bounds.lowerBound + bounds.upperBound - 1)
            glow(center, 0, 94, index == 0 ? 0x0badee : 0xcf127d, 0.17 * energy)
            for layer in palettes.indices {
                let lead = Double(layer) / 6
                let start = 0.045 + delay + 0.135 * (1 - lead)
                let p = smooth(t, start, start + 0.49)
                let angle = -106 * (1 - p)
                let offset = (lead - 0.5) * 42 * energy
                let front = layer == 6
                let a = front ? smooth(t, 0.39 + delay, 0.67 + delay) : energy * (0.21 + 0.18 * lead)
                guard a > 0 else { continue }
                panes.append(Pane(left: bounds.lowerBound, width: bounds.upperBound - bounds.lowerBound,
                                  angle: angle, offset: offset, opacity: a, colors: palettes[layer]))
            }
        }
    }

    private mutating func smile(_ t: Double, _ hasLogo: Bool, _ layout: LogoLayout) {
        glow(0, 85, 510, 0x0062bc, 0.92)
        glow(0, 45, 170, 0x009bff, 0.5)
        let p = smooth(t, 0.27, 0.64)
        let a = 1 - smooth(t, 0.63, 0.84)
        if hasLogo {
            // Reveal the word first, then the smile in the bottom of the image.
            wipe = 1.2 * smooth(t, 0.11, 0.39)
            if let tip = layout.point(p) {
                let edge = 0.59 + tip.x / 224
                lowerWipe = edge * smooth(t, 0.24, 0.31) + 0.55 * smooth(t, 0.56, 0.7)
                spark(tip, 12 * a * smooth(t, 0.27, 0.37), 0x41ccff)
            }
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
            case let .shade(points, start, end, colors, alpha):
                var path = Path()
                path.addLines(points)
                path.closeSubpath()
                let gradient = Gradient(colors: colors.map { Color(introRGB: $0).opacity(alpha) })
                context.fill(path, with: .linearGradient(gradient, startPoint: start, endPoint: end))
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
