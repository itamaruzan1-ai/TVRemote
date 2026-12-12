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

    @State private var holdDir: Key?
    @State private var holdDistance: CGFloat = 0
    @State private var repeatTimer: Timer?
    @State private var ticks = 0

    /// How far the finger must travel to move one step.
    private var threshold: CGFloat { Store.shared.swipeThreshold }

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
        guard anchor != nil else {
            anchor = p
            start = p
            moved = false
            emitted = false
            longActive = false
            holdDir = nil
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
        let dx = p.x - start.x, dy = p.y - start.y
        let d = hypot(dx, dy)
        if d > 12 {
            moved = true
            longTimer?.invalidate()
        }
        holdDistance = d

        // Back near the starting point → stop repeating.
        if d < threshold * 0.55 {
            if holdDir != nil { holdDir = nil; stopRepeat() }
            return
        }
        guard d >= threshold else { return }

        let horizontal = abs(dx) > abs(dy)
        let dir: Key = horizontal ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)
        if let cur = holdDir {
            if cur == dir { return }
            // Only switch direction when the new axis clearly dominates.
            let ratio = horizontal ? abs(dx) / max(1, abs(dy)) : abs(dy) / max(1, abs(dx))
            let sameAxis = (cur == .left || cur == .right) == horizontal
            if !sameAxis && ratio < 1.4 { return }
        }
        holdDir = dir
        fire(dir)
        startRepeat()
    }

    /// One step right away, then – while the finger stays held out – another step
    /// every ~0.4s (faster the further the finger is from where it started).
    private func startRepeat() {
        repeatTimer?.invalidate()
        ticks = 0
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            guard let dir = holdDir else { return }
            ticks += 1
            let near = max(1, Int((Store.shared.repeatInterval / 0.1).rounded()))
            let first = max(3, near + 1)                     // short pause before repeating starts
            let every = holdDistance > threshold * 3.2 ? max(1, near / 2) : near   // faster when far
            if ticks >= first && (ticks - first) % every == 0 {
                fire(dir)
            }
        }
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    private func ended(_ p: CGPoint) {
        longTimer?.invalidate()
        stopRepeat()
        defer {
            holdDir = nil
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
