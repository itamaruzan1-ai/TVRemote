import SwiftUI

/// Pictures that were already shown, ready at once: no blank moment when the same poster appears elsewhere.
final class Pictures {
    static let shared = Pictures()
    private let cache = NSCache<NSURL, UIImage>()

    init() { cache.totalCostLimit = 140 * 1024 * 1024 }

    func ready(_ url: URL?) -> UIImage? { url.flatMap { cache.object(forKey: $0 as NSURL) } }

    @discardableResult
    func load(_ url: URL) async -> UIImage? {
        if let i = ready(url) { return i }
        guard let (d, _) = try? await URLSession.shared.data(from: url), let raw = UIImage(data: d) else { return nil }
        let i = await raw.byPreparingForDisplay() ?? raw
        cache.setObject(i, forKey: url as NSURL, cost: Int(i.size.width * i.scale * i.size.height * i.scale * 4))
        return i
    }
}

/// Where a poster is on the screen, asked only when it is needed (nothing is measured while scrolling).
@MainActor
enum Spots {
    private final class Weak { weak var view: UIView?; init(_ v: UIView) { view = v } }
    private static var views: [String: Weak] = [:]

    fileprivate static func set(_ v: UIView, _ id: String) {
        if views.count > 400 { views = views.filter { $0.value.view != nil } }
        views[id] = Weak(v)
    }

    static func frame(_ id: String) -> CGRect? {
        guard let v = views[id]?.view, v.window != nil, v.bounds.width > 0 else { return nil }
        return v.convert(v.bounds, to: nil)
    }
}

private struct SpotProbe: UIViewRepresentable {
    let id: String
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        Spots.set(v, id)
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { Spots.set(v, id) }
}

private struct FlyingSpotKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    /// The poster that left its place and is now the open page.
    var flyingSpot: String? {
        get { self[FlyingSpotKey.self] }
        set { self[FlyingSpotKey.self] = newValue }
    }
}

private struct SpotModifier: ViewModifier {
    let id: String
    @Environment(\.flyingSpot) private var flying
    func body(content: Content) -> some View {
        content.opacity(flying == id ? 0 : 1).background(SpotProbe(id: id))
    }
}

extension View {
    /// A place a poster can fly from and come back to.
    func spot(_ id: String) -> some View { modifier(SpotModifier(id: id)) }
}

/// The poster on its way. Animatable, so that it also rises and settles between the two places.
private struct Flyer: View, Animatable {
    let trip: FlightPage.Trip
    let from: CGRect
    let to: CGRect
    let root: CGPoint
    var p: CGFloat

    var animatableData: CGFloat {
        get { p }
        set { p = newValue }
    }

    var body: some View {
        let lift = max(0, sin(min(1, max(0, p)) * .pi))
        let w = (from.width + (to.width - from.width) * p) * (1 + 0.05 * lift)
        GeometryReader { _ in
            Poster(url: trip.match.poster, points: trip.points)
                .frame(width: max(1, w), height: max(1, w * 1.5))
                .clipShape(RoundedRectangle(cornerRadius: max(0, trip.corner + (10 - trip.corner) * p), style: .continuous))
                .shadow(color: .black.opacity(0.3 + 0.35 * Double(lift)), radius: 10 + 16 * lift, y: 5 + 9 * lift)
                .position(x: from.midX + (to.midX - from.midX) * p - root.x,
                          y: from.midY + (to.midY - from.midY) * p - root.y)
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
    }
}

/// The page of a title, over everything: its poster flies here from where it was tapped, and back.
private struct TouchKey: UIViewRepresentable {
    let action: () -> Void

    final class Control: UIControl {
        var action: () -> Void = {}
        @objc func tapped() { action() }
    }

    func makeUIView(context: Context) -> Control {
        let c = Control()
        c.backgroundColor = .clear
        c.action = action
        c.addTarget(c, action: #selector(Control.tapped), for: .touchUpInside)
        return c
    }

    func updateUIView(_ c: Control, context: Context) { c.action = action }
}

struct FlightPage: View {
    struct Trip: Equatable {
        let match: MediaMatch
        let source: String
        let corner: CGFloat
        let points: CGFloat         // the width it was shown at, so the very same picture flies
    }

    let trip: Trip
    let busy: Bool
    let play: (Episode?) -> Void
    let closed: () -> Void

    @State private var p: CGFloat = 0               // 0 on the shelf, 1 in the page
    @State private var landed = false
    @State private var from: CGRect?
    @State private var to: CGRect?
    @State private var leaving = false
    @State private var pull: CGFloat = 0

    private static let page = "title.page", poster = "title.poster"

    var body: some View {
        ZStack {
            ZStack {
                Color(white: 0.09)
                Ambient(url: trip.match.poster)
            }
            .ignoresSafeArea()
            .opacity(min(1, p * 1.6))
            TitlePage(match: trip.match, busy: busy, posterSpot: Self.poster, posterVisible: landed,
                      pulling: { v in withAnimation(v == 0 ? .spring(response: 0.35, dampingFraction: 0.8) : nil) { pull = v } },
                      pulledDown: close, play: play)
                .opacity(max(0, (p - 0.25) / 0.75))
                .offset(y: (1 - p) * 26)
            back.opacity(p)
            if !landed, let from {
                Flyer(trip: trip, from: from, to: to ?? from, root: Spots.frame(Self.page)?.origin ?? .zero, p: p)
            }
        }
        .background(SpotProbe(id: Self.page).ignoresSafeArea())
        .scaleEffect(1 - 0.07 * pull)
        .overlay(alignment: .leading) { edge }
        .onAppear(perform: open)
    }

    private var back: some View {
        VStack {
            HStack {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .glassKey(Circle())
                    // The bar of the page behind has keys in this very place and took the touches.
                    // A real UIKit control lies above it.
                    .overlay { TouchKey(action: close).padding(-8) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("חזרה")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { close() }
                Spacer()
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }

    /// Swiping in from the right edge goes back, like everywhere on the phone.
    private var edge: some View {
        Color.clear
            .frame(width: 22)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { pull = min(1, max(0, -$0.translation.width / 220)) }
                    .onEnded { v in
                        let go = v.translation.width < -70 || v.predictedEndTranslation.width < -200
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { pull = 0 }
                        if go { close() }
                    }
            )
    }

    private func open() {
        from = Spots.frame(trip.source)
        if from == nil { landed = true }
        // The page has to be laid out once before it can tell where its poster is.
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                // The page waits 26 points lower until it opens.
                to = Spots.frame(Self.poster)?.offsetBy(dx: 0, dy: -26)
                withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { p = 1 } completion: { if !leaving { landed = true } }
            }
        }
    }

    private func close() {
        guard !leaving else { return }
        leaving = true
        Haptics.tick()
        from = Spots.frame(trip.source)                 // its shelf may have moved meanwhile
        if let now = Spots.frame(Self.poster), landed { to = now }
        landed = from == nil                            // nowhere to fly to: just fade
        withAnimation(.spring(response: 0.44, dampingFraction: 0.88)) { p = 0 } completion: { closed() }
    }
}
