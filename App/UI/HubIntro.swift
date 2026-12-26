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
        for h in Hub.all {
            guard let place = Self.places[h.id],
                  let url = await Taste.shared.brandLogo(Hub.Brand(id: h.id, title: h.title, logo: place)),
                  let image = await Pictures.shared.load(url) else { continue }
            images[h.id] = image
        }
        if images.isEmpty { asked = false }         // no net: another time
    }
}

/// Opening a service, like opening an app: its icon grows out of its place and fills the screen with the service's color,
/// the logo shows for a moment with a light passing through it, and the page is behind. A tap skips it.
struct HubIntro: View {
    let hub: Hub
    let icon: URL?
    let from: CGRect?           // the icon that was tapped, on the screen
    let done: () -> Void

    @ObservedObject private var marks = HubMarks.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start = Date()
    @State private var beat = 0             // felt when the logo has arrived

    private static let length = 1.15

    var body: some View {
        GeometryReader { g in
            let page = g.frame(in: .global)
            TimelineView(.animation) { clock in
                let t = min(Self.length, max(0, clock.date.timeIntervalSince(start)))
                let grown = still || from == nil ? 1 : Self.settle(t, 0, 0.42)
                let out = Self.ease(t, 0.88, Self.length)
                ZStack {
                    screen(grown, page)
                    logo(t)
                        .position(x: page.width / 2, y: page.height / 2)
                }
                .scaleEffect(still ? 1 : 1 + 0.05 * out)
                .opacity((still || from == nil ? Self.ease(t, 0, 0.2) : 1) * (1 - out))
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: done)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
        .sensoryFeedback(.impact(weight: .light), trigger: beat)
        .task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            beat += 1
            try? await Task.sleep(nanoseconds: UInt64((Self.length - 0.4) * 1_000_000_000))
            if !Task.isCancelled { done() }
        }
    }

    /// The icon on its way to being the whole screen.
    private func screen(_ p: Double, _ page: CGRect) -> some View {
        let a = from.map { $0.offsetBy(dx: -page.minX, dy: -page.minY) } ?? CGRect(origin: .zero, size: page.size)
        let w = a.width + (page.width - a.width) * p, h = a.height + (page.height - a.height) * p
        let x = a.midX + (page.width / 2 - a.midX) * p, y = a.midY + (page.height / 2 - a.midY) * p
        return ZStack {
            Color.black
            LinearGradient(colors: [hub.tint, hub.tint.opacity(0.45)], startPoint: .top, endPoint: .bottom)
            if let icon, from != nil {
                Poster(url: icon, points: 62)
                    .frame(width: 62 + 70 * p, height: 62 + 70 * p)
                    .clipShape(RoundedRectangle(cornerRadius: 16 + 12 * p, style: .continuous))
                    .opacity(1 - Self.ease(p, 0.25, 0.75))
            }
        }
        .frame(width: max(1, w), height: max(1, h))
        .clipShape(RoundedRectangle(cornerRadius: 16 + 26 * p, style: .continuous))
        .position(x: x, y: y)
    }

    private func logo(_ t: Double) -> some View {
        let come = Self.ease(t, 0.2, 0.5)
        return Group {
            if let image = marks.images[hub.id] {
                Image(uiImage: image).renderingMode(.template).resizable().aspectRatio(contentMode: .fit)
                    .foregroundStyle(.white)
                    .frame(width: 210, height: 100)
                    .overlay {
                        if !still {
                            LinearGradient(colors: [.clear, .black.opacity(0.4), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 80)
                                .rotationEffect(.degrees(14))
                                .offset(x: -190 + 380 * Self.ease(t, 0.42, 0.88))
                                .frame(width: 210, height: 100)
                                .mask { Image(uiImage: image).resizable().aspectRatio(contentMode: .fit) }
                        }
                    }
            } else {
                Text(hub.title).font(.system(size: 40, weight: .heavy)).foregroundStyle(.white)
            }
        }
        .scaleEffect(still ? 1 : 0.86 + 0.14 * come)
        .opacity(come)
    }

    /// 0 before a, 1 after b, soft at both ends.
    private static func ease(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(1, max(0, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
    }
    /// Quick to leave and slow to arrive, as the phone opens apps.
    private static func settle(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(1, max(0, (t - a) / (b - a)))
        return 1 - pow(1 - x, 3.2)
    }
}
