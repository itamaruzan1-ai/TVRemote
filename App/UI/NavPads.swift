import SwiftUI

/// Apple-style swipe area: swipe to move, tap to select, hold for long-press.
struct TouchPad: View {
    let onMove: (Key) -> Void
    let onSelect: () -> Void
    let onLongStart: () -> Void
    let onLongEnd: () -> Void
    var fill: Color = Theme.surface
    var cornerRadius: CGFloat = 30

    @State private var anchor: CGPoint?
    @State private var start: CGPoint = .zero
    @State private var moved = false
    @State private var emitted = false
    @State private var longTimer: Timer?
    @State private var longActive = false
    @State private var touch: CGPoint?
    @State private var flash: Key?

    private let step: CGFloat = 46

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fill)
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)

                edgeGlow(geo.size)

                if let t = touch {
                    Circle()
                        .fill(RadialGradient(colors: [.white.opacity(longActive ? 0.35 : 0.18), .clear],
                                             center: .center, startRadius: 2, endRadius: 46))
                        .frame(width: 92, height: 92)
                        .position(t)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { v in changed(v.location) }
                    .onEnded { v in ended(v.location) }
            )
        }
    }

    @ViewBuilder
    private func edgeGlow(_ size: CGSize) -> some View {
        if let k = flash {
            Ellipse()
                .fill(RadialGradient(colors: [.white.opacity(0.22), .clear], center: .center, startRadius: 1, endRadius: 90))
                .frame(width: 180, height: 180)
                .position(glowPoint(k, size))
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    private func glowPoint(_ k: Key, _ size: CGSize) -> CGPoint {
        switch k {
        case .up: return CGPoint(x: size.width / 2, y: 0)
        case .down: return CGPoint(x: size.width / 2, y: size.height)
        case .left: return CGPoint(x: 0, y: size.height / 2)
        default: return CGPoint(x: size.width, y: size.height / 2)
        }
    }

    private func changed(_ p: CGPoint) {
        touch = p
        guard let a = anchor else {
            anchor = p
            start = p
            moved = false
            emitted = false
            longActive = false
            longTimer?.invalidate()
            longTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { _ in
                if !moved {
                    longActive = true
                    Haptics.strong()
                    onLongStart()
                }
            }
            return
        }
        if longActive { return }
        if hypot(p.x - start.x, p.y - start.y) > 12 {
            moved = true
            longTimer?.invalidate()
        }
        let dx = p.x - a.x, dy = p.y - a.y
        if abs(dx) >= step && abs(dx) > abs(dy) {
            let k: Key = dx > 0 ? .right : .left
            fire(k)
            anchor = CGPoint(x: a.x + (dx > 0 ? step : -step), y: p.y)
        } else if abs(dy) >= step && abs(dy) > abs(dx) {
            let k: Key = dy > 0 ? .down : .up
            fire(k)
            anchor = CGPoint(x: p.x, y: a.y + (dy > 0 ? step : -step))
        }
    }

    private func ended(_ p: CGPoint) {
        longTimer?.invalidate()
        defer {
            anchor = nil
            withAnimation(.easeOut(duration: 0.2)) { touch = nil }
            longActive = false
        }
        if longActive {
            onLongEnd()
            return
        }
        let dx = p.x - start.x, dy = p.y - start.y
        let dist = hypot(dx, dy)
        if !moved && dist < 12 {
            Haptics.click()
            onSelect()
        } else if !emitted && dist >= 18 {
            // short flick
            fire(abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up))
        }
    }

    private func fire(_ k: Key) {
        emitted = true
        Haptics.tick()
        onMove(k)
        withAnimation(.easeOut(duration: 0.08)) { flash = k }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            withAnimation(.easeOut(duration: 0.25)) { if flash == k { flash = nil } }
        }
    }
}

/// Classic D-pad ring with an OK button.
struct DPad: View {
    let onMove: (Key) -> Void
    let onSelect: () -> Void
    let onLongStart: () -> Void
    let onLongEnd: () -> Void
    var diameter: CGFloat = 270

    var body: some View {
        ZStack {
            Circle().fill(Theme.surface)
            Circle().strokeBorder(Color.white.opacity(0.06), lineWidth: 1)

            arrow("chevron.up", .up).offset(y: -diameter * 0.36)
            arrow("chevron.down", .down).offset(y: diameter * 0.36)
            arrow("chevron.left", .left).offset(x: -diameter * 0.36)
            arrow("chevron.right", .right).offset(x: diameter * 0.36)

            PressButton(action: { Haptics.click(); onSelect() },
                        longStart: onLongStart,
                        longEnd: onLongEnd) { pressed in
                ZStack {
                    Circle().fill(pressed ? Theme.buttonPressed : Theme.button)
                    Text("OK")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.glyph)
                }
                .frame(width: diameter * 0.38, height: diameter * 0.38)
                .scaleEffect(pressed ? 0.95 : 1)
            }
            .frame(width: diameter * 0.38, height: diameter * 0.38)
        }
        .frame(width: diameter, height: diameter)
    }

    private func arrow(_ symbol: String, _ key: Key) -> some View {
        PressButton(repeats: true, action: { onMove(key) }) { pressed in
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(pressed ? Color.white : Theme.glyph.opacity(0.75))
                .frame(width: diameter * 0.26, height: diameter * 0.26)
                .background(Circle().fill(pressed ? Theme.buttonPressed.opacity(0.7) : .clear))
        }
        .frame(width: diameter * 0.26, height: diameter * 0.26)
    }
}
