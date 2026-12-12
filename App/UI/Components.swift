import SwiftUI
import UIKit

enum Theme {
    static let bg = Color.black
    static let surface = Color(white: 0.10)
    static let button = Color(white: 0.165)
    static let buttonPressed = Color(white: 0.30)
    static let glyph = Color.white.opacity(0.92)
}

enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let heavy = UIImpactFeedbackGenerator(style: .medium)
    private static let select = UISelectionFeedbackGenerator()

    private static var on: Bool { Store.shared.haptics }
    static func tap() { if on { light.impactOccurred() } }
    static func tick() { if on { select.selectionChanged() } }
    static func strong() { if on { heavy.impactOccurred() } }
    static func click() { if on { rigid.impactOccurred(intensity: 0.7) } }
}

/// A press-aware button: fires on release, can auto-repeat while held,
/// or fire a separate long-press action.
struct PressButton<Label: View>: View {
    var repeats: Bool
    var action: () -> Void
    var longStart: (() -> Void)?
    var longEnd: (() -> Void)?
    var label: (Bool) -> Label

    init(repeats: Bool = false,
         action: @escaping () -> Void,
         longStart: (() -> Void)? = nil,
         longEnd: (() -> Void)? = nil,
         @ViewBuilder label: @escaping (Bool) -> Label) {
        self.repeats = repeats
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
            timer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { _ in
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
            ZStack {
                Circle().fill(pressed ? Theme.buttonPressed : Theme.button)
                Image(systemName: symbol)
                    .font(.system(size: glyphSize, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: size, height: size)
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

struct AppTile: View {
    let shortcut: AppShortcut
    var size: CGFloat = 58
    var showName = true

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(LinearGradient(colors: [shortcut.color.opacity(1), shortcut.color.opacity(0.72)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: shortcut.symbol)
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .shadow(color: shortcut.color.opacity(0.35), radius: 8, y: 3)
            if showName {
                Text(shortcut.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .frame(width: size + 14)
            }
        }
    }
}
