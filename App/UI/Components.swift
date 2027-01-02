import SwiftUI
import UIKit
import CoreImage

enum Theme {
    static let bg = Color.black
    /// Measured on Apple's remote: 28,28,30.
    static let button = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    static let surface = button
    static let buttonPressed = Color(white: 0.30)
    static let glyph = Color.white.opacity(0.92)
}

extension View {
    /// A drop of clear glass, or a full color when it is on.
    @ViewBuilder
    func clearGlass<S: Shape>(_ shape: S, lit: Color? = nil) -> some View {
        if let lit {
            background(shape.fill(lit))
        } else if #available(iOS 26.0, *), Store.shared.liquidGlass {
            glassEffect(.regular, in: shape)
        } else {
            background(shape.fill(Color.white.opacity(0.12)))
        }
    }
}

extension View {
    /// Liquid Glass on iOS 26 and up; a flat fill on older systems or when it is turned off.
    /// The press effect stays ours, so keys react at once.
    @ViewBuilder
    func glassKey<S: Shape>(_ shape: S, pressed: Bool = false) -> some View {
        if #available(iOS 26.0, *), Store.shared.liquidGlass {
            self.glassEffect(.regular.tint(pressed ? Color.white.opacity(0.2) : Theme.button.opacity(0.6)), in: shape)
        } else {
            self.background(shape.fill(pressed ? Theme.buttonPressed : Theme.button))
        }
    }
}

/// The iPad: the same pages with larger pictures and as many in a row as there is room for.
enum Pad {
    static let on = MainActor.assumeIsolated { UIDevice.current.userInterfaceIdiom == .pad }
    static func size(_ v: CGFloat) -> CGFloat { on ? (v * 1.35).rounded() : v }
    static func columns(_ spacing: CGFloat) -> [GridItem] {
        on ? [GridItem(.adaptive(minimum: 148, maximum: 220), spacing: spacing * 1.35)] : Array(repeating: GridItem(.flexible(), spacing: spacing), count: 3)
    }
}

/// Opening an app from the remote: asks first when another app is on screen.
@MainActor
final class AppLauncher: ObservableObject {
    static let shared = AppLauncher()
    @Published var pending: AppShortcut?

    nonisolated static func isHome(_ pkg: String?) -> Bool {
        guard let pkg else { return true }
        return pkg == UserDefaults.standard.string(forKey: "homePackage") || ["launcher", "setupwraith", "backdrop", "dream", "monet"].contains { pkg.lowercased().contains($0) }
    }
    /// The TV itself said which app is its home.
    nonisolated static func learn(home: String) {
        if UserDefaults.standard.string(forKey: "homePackage") != home { UserDefaults.standard.set(home, forKey: "homePackage") }
    }

    func request(_ s: AppShortcut) {
        let remote = RemoteSession.shared
        func free() -> Bool { AppLauncher.isHome(remote.currentApp) || remote.currentApp == s.effectivePackage }
        if free() { return remote.open(s) }
        // Before it asks whether to leave an app, it makes sure that the TV is still there.
        Task {
            await remote.look()
            if free() { remote.open(s) } else { pending = s }
        }
    }
}

enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let heavy = UIImpactFeedbackGenerator(style: .medium)
    private static let select = UISelectionFeedbackGenerator()
    private static let soft = UIImpactFeedbackGenerator(style: .soft)

    private static var on: Bool { Store.shared.haptics }
    static func tap() { if on { light.impactOccurred() } }
    static func tick() { if on { select.selectionChanged() } }
    static func strong() { if on { heavy.impactOccurred() } }
    static func pop(_ strength: Double) { if on { soft.impactOccurred(intensity: strength) } }
    static func click() { if on { rigid.impactOccurred(intensity: 0.7) } }
    static func liked() { if on { heavy.impactOccurred() } }
    static func saved() { if on { light.impactOccurred() } }
}

/// A press-aware button: fires on release, can auto-repeat while held,
/// or fire a separate long-press action.
struct PressButton<Label: View>: View {
    var repeats: Bool
    var action: () -> Void
    var longStart: (() -> Void)?
    var longEnd: (() -> Void)?
    var label: (Bool) -> Label
    var longDelay: Double

    init(repeats: Bool = false,
         longDelay: Double = 0.55,
         action: @escaping () -> Void,
         longStart: (() -> Void)? = nil,
         longEnd: (() -> Void)? = nil,
         @ViewBuilder label: @escaping (Bool) -> Label) {
        self.repeats = repeats
        self.longDelay = longDelay
        self.action = action
        self.longStart = longStart
        self.longEnd = longEnd
        self.label = label
    }

    @State private var pressed = false
    @State private var timer: Timer?
    @State private var longFired = false

    var body: some View {
        label(pressed)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !pressed { pressed = true; begin() }
                    }
                    .onEnded { _ in end() }
            )
            .animation(.easeOut(duration: 0.12), value: pressed)
    }

    private func begin() {
        Haptics.tap()
        longFired = false
        timer?.invalidate()
        if repeats {
            action()
            timer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { _ in
                timer = Timer.scheduledTimer(withTimeInterval: 0.13, repeats: true) { _ in
                    action()
                    Haptics.tick()
                }
            }
        } else if longStart != nil {
            timer = Timer.scheduledTimer(withTimeInterval: longDelay, repeats: false) { _ in
                longFired = true
                Haptics.strong()
                longStart?()
            }
        }
    }

    private func end() {
        pressed = false
        timer?.invalidate()
        timer = nil
        if repeats { return }
        if longFired {
            longEnd?()
        } else {
            action()
        }
    }
}

/// Round Apple-remote style button.
struct CircleKey: View {
    let symbol: String
    var size: CGFloat = 72
    var glyphSize: CGFloat = 24
    var repeats = false
    var tint: Color = Theme.glyph
    let action: () -> Void

    var body: some View {
        PressButton(repeats: repeats, action: action) { pressed in
            Image(systemName: symbol)
                .font(.system(size: glyphSize, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .glassKey(Circle(), pressed: pressed)
            .scaleEffect(pressed ? 0.93 : 1)
        }
        .frame(width: size, height: size)
    }
}

/// Vertical volume pill with + and −.
struct VolumePill: View {
    var width: CGFloat = 72
    var height: CGFloat = 162
    let up: () -> Void
    let down: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            half("plus", up)
            Rectangle().fill(Color.white.opacity(0.08)).frame(width: width * 0.4, height: 1)
            half("minus", down)
        }
        .frame(width: width, height: height)
        .background(Capsule().fill(Theme.button))
        .clipShape(Capsule())
    }

    private func half(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        PressButton(repeats: true, action: action) { pressed in
            ZStack {
                Rectangle().fill(pressed ? Theme.buttonPressed : Color.clear)
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.glyph)
            }
            .frame(width: width, height: height / 2)
        }
    }
}

/// Small pill button (media row).
struct SmallKey: View {
    let symbol: String
    var repeats = false
    let action: () -> Void

    var body: some View {
        PressButton(repeats: repeats, action: action) { pressed in
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.glyph)
                .frame(width: 64, height: 40)
                .background(Capsule().fill(pressed ? Theme.buttonPressed : Theme.button))
                .scaleEffect(pressed ? 0.94 : 1)
        }
    }
}

/// Button that fills whatever frame it is given – a circle when square, a capsule otherwise.
struct KeyTile: View {
    let symbol: String
    var repeats = false
    var tint: Color = Theme.glyph
    let action: () -> Void

    var body: some View {
        GeometryReader { geo in
            let m = min(geo.size.width, geo.size.height)
            PressButton(repeats: repeats, action: action) { pressed in
                Image(systemName: symbol)
                    .font(.system(size: max(14, m * 0.32), weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .glassKey(RoundedRectangle(cornerRadius: m / 2, style: .continuous), pressed: pressed)
                .scaleEffect(pressed ? 0.94 : 1)
            }
        }
    }
}

/// The icon of an app shortcut: custom image if there is one, otherwise symbol + color.
struct AppIconView: View {
    let shortcut: AppShortcut
    var height: CGFloat
    var shape: TileShape = .square

    var width: CGFloat { shape == .banner ? height * 16 / 9 : height }
    private var radius: CGFloat { height * (shape == .banner ? 0.16 : 0.24) }

    var body: some View {
        ZStack {
            if let img = ImageStore.load(shortcut.imageFile) {
                let wide = img.size.width / max(1, img.size.height) > 1.3
                if shape == .banner && !wide {
                    // Square icon on a banner: centre it on its own average colour.
                    if !img.seeThrough { Rectangle().fill(Color(uiColor: img.averageColor ?? .darkGray)) }
                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fit)
                        .frame(height: height * 0.78)
                        .clipShape(RoundedRectangle(cornerRadius: height * 0.16, style: .continuous))
                } else {
                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
                }
            } else {
                LinearGradient(colors: [shortcut.color, shortcut.color.opacity(0.72)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: shortcut.symbol)
                    .font(.system(size: height * 0.42, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct AppTile: View {
    let shortcut: AppShortcut
    var size: CGFloat = 58
    var showName = true
    var shape: TileShape = .square

    var body: some View {
        let icon = AppIconView(shortcut: shortcut, height: size, shape: shape)
        VStack(spacing: 6) {
            icon.shadow(color: .black.opacity(0.35), radius: 6, y: 3)
            if showName {
                Text(shortcut.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .frame(width: icon.width + 10)
            }
        }
    }
}

/// The row/grid of quick-launch apps, used by both designs.
struct ShortcutsStrip: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    var onEdit: () -> Void = {}
    var editing = false

    var body: some View {
        GeometryReader { geo in
            let titleH: CGFloat = store.showShortcutsTitle ? 24 : 0
            let labelH: CGFloat = store.showAppNames ? 20 : 0
            let availH = geo.size.height - titleH
            let iconH = max(30, min(64, availH - labelH - 8))
            let rowH = iconH + labelH + 10
            let rowsFit = max(1, Int(availH / rowH))
            VStack(spacing: 4) {
                if store.showShortcutsTitle {
                    HStack {
                        Text("גישה מהירה")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Button("עריכה", action: onEdit)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .frame(height: titleH)
                    .padding(.horizontal, 4)
                }
                if rowsFit >= 2 {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth(iconH) + 4), spacing: 10)], spacing: 8) {
                            tiles(iconH)
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) { tiles(iconH) }
                            .padding(.horizontal, 4)
                            .frame(minWidth: geo.size.width,
                                   alignment: store.centerShortcuts ? .center : .leading)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
        .allowsHitTesting(!editing)
    }

    private func tileWidth(_ h: CGFloat) -> CGFloat {
        store.tileShape == .banner ? h * 16 / 9 : h
    }

    @ViewBuilder
    private func tiles(_ iconH: CGFloat) -> some View {
        ForEach(store.shortcuts) { s in
            Button {
                Haptics.click()
                AppLauncher.shared.request(s)
            } label: {
                AppTile(shortcut: s, size: iconH, showName: store.showAppNames, shape: store.tileShape)
            }
            .buttonStyle(TileStyle())
        }
    }
}

extension UIImage {
    var averageColor: UIColor? {
        guard let ci = CIImage(image: self) else { return nil }
        let ext = CIVector(x: ci.extent.origin.x, y: ci.extent.origin.y, z: ci.extent.size.width, w: ci.extent.size.height)
        guard let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: ext]),
              let out = f.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: kCFNull as Any])
            .render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }
}
