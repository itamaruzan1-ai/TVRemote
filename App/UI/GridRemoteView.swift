import SwiftUI

/// The customizable remote: widgets on a 4-column grid that can be moved,
/// resized, added and removed – like the iPhone home screen.
struct GridRemoteView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @Binding var editing: Bool
    var openKeyboard: () -> Void
    var openShortcuts: () -> Void

    private enum Mode { case move, resize }
    @State private var activeID: UUID?
    @State private var mode: Mode = .move
    @State private var translation: CGSize = .zero

    private let gap: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let cw = geo.size.width / CGFloat(Grid.cols)
            let ch = geo.size.height / CGFloat(Grid.rows)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !editing)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                ZStack(alignment: .topLeading) {
                    // background: long-press anywhere empty to start editing
                    Color.black.opacity(0.001)
                        .onLongPressGesture(minimumDuration: 0.5) { startEditing() }

                    if editing { cellDots(cw: cw, ch: ch) }

                    if let ghost = ghostItem(cw: cw, ch: ch) {
                        let ok = Grid.fits(ghost, in: store.layout)
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(ok ? Color.white.opacity(0.55) : Color.red.opacity(0.8),
                                          style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                            .background(RoundedRectangle(cornerRadius: 18).fill((ok ? Color.white : Color.red).opacity(0.06)))
                            .frame(width: CGFloat(ghost.w) * cw - gap, height: CGFloat(ghost.h) * ch - gap)
                            .position(x: (CGFloat(ghost.x) + CGFloat(ghost.w) / 2) * cw,
                                      y: (CGFloat(ghost.y) + CGFloat(ghost.h) / 2) * ch)
                            .allowsHitTesting(false)
                    }

                    ForEach(Array(store.layout.enumerated()), id: \.element.id) { idx, item in
                        cell(item, index: idx, cw: cw, ch: ch, time: t)
                    }
                }
                .coordinateSpace(name: "grid")
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: one widget

    @ViewBuilder
    private func cell(_ item: LayoutItem, index: Int, cw: CGFloat, ch: CGFloat, time: Double) -> some View {
        let active = activeID == item.id
        let dx = active && mode == .move ? translation.width : 0
        let dy = active && mode == .move ? translation.height : 0
        let rw = active && mode == .resize ? translation.width : 0
        let rh = active && mode == .resize ? translation.height : 0
        let w = max(cw, CGFloat(item.w) * cw + rw)
        let h = max(ch, CGFloat(item.h) * ch + rh)
        let angle = editing && !active ? sin(time * 22 + Double(index) * 1.7) * 1.4 : 0
        let usable = remote.looksConnected || editing

        WidgetContent(item: item,
                      openKeyboard: openKeyboard,
                      openShortcuts: openShortcuts,
                      editing: editing)
            .frame(width: w - gap, height: h - gap)
            .opacity(usable ? 1 : 0.4)
            .allowsHitTesting(!editing && remote.looksConnected)
            .overlay(alignment: .topLeading) {
                if editing {
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            store.layout.removeAll { $0.id == item.id }
                        }
                        Haptics.tap()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundStyle(.black)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color(white: 0.85)))
                    }
                    .offset(x: -8, y: -8)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if editing {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white))
                        .shadow(radius: 3)
                        .offset(x: 6, y: 6)
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("grid"))
                                .onChanged { v in
                                    if activeID != item.id { activeID = item.id; mode = .resize; Haptics.tap() }
                                    translation = v.translation
                                }
                                .onEnded { _ in commit(item, cw: cw, ch: ch) }
                        )
                }
            }
            .scaleEffect(active ? 1.04 : 1)
            .shadow(color: .black.opacity(active ? 0.5 : 0), radius: 16, y: 8)
            .rotationEffect(.degrees(angle))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("grid"))
                    .onChanged { v in
                        if activeID != item.id { activeID = item.id; mode = .move; Haptics.tap() }
                        translation = v.translation
                    }
                    .onEnded { _ in commit(item, cw: cw, ch: ch) },
                including: editing ? .all : .subviews
            )
            .position(x: CGFloat(item.x) * cw + w / 2 + dx,
                      y: CGFloat(item.y) * ch + h / 2 + dy)
            .zIndex(active ? 10 : 0)
    }

    // MARK: edit logic

    private func startEditing() {
        guard !editing else { return }
        Haptics.strong()
        withAnimation(.easeInOut(duration: 0.2)) { editing = true }
    }

    private func candidate(_ item: LayoutItem, cw: CGFloat, ch: CGFloat) -> LayoutItem {
        var c = item
        if mode == .move {
            c.x = item.x + Int((translation.width / cw).rounded())
            c.y = item.y + Int((translation.height / ch).rounded())
            c.x = min(max(0, c.x), Grid.cols - c.w)
            c.y = min(max(0, c.y), Grid.rows - c.h)
        } else {
            let mn = item.kind.minSize, mx = item.kind.maxSize
            c.w = min(max(mn.w, item.w + Int((translation.width / cw).rounded())), min(mx.w, Grid.cols - item.x))
            c.h = min(max(mn.h, item.h + Int((translation.height / ch).rounded())), min(mx.h, Grid.rows - item.y))
        }
        return c
    }

    private func ghostItem(cw: CGFloat, ch: CGFloat) -> LayoutItem? {
        guard let id = activeID, let item = store.layout.first(where: { $0.id == id }) else { return nil }
        return candidate(item, cw: cw, ch: ch)
    }

    private func commit(_ item: LayoutItem, cw: CGFloat, ch: CGFloat) {
        let c = candidate(item, cw: cw, ch: ch)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
            if Grid.fits(c, in: store.layout), let i = store.layout.firstIndex(where: { $0.id == item.id }) {
                store.layout[i] = c
                Haptics.tap()
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
            activeID = nil
            translation = .zero
        }
    }

    private func cellDots(cw: CGFloat, ch: CGFloat) -> some View {
        Canvas { ctx, size in
            for r in 0...Grid.rows {
                for c in 0...Grid.cols {
                    let p = CGPoint(x: CGFloat(c) * cw, y: CGFloat(r) * ch)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)),
                             with: .color(.white.opacity(0.18)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// What a widget shows, given its kind.
struct WidgetContent: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    let item: LayoutItem
    var openKeyboard: () -> Void
    var openShortcuts: () -> Void
    var editing: Bool

    var body: some View {
        switch item.kind {
        case .touchpad:
            TouchPad(onMove: { remote.press($0) },
                     onSelect: { remote.press(.center) },
                     onLongStart: { remote.press(.center, .startLong) },
                     onLongEnd: { remote.press(.center, .endLong) })
        case .dpad:
            GeometryReader { g in
                DPad(onMove: { remote.press($0) },
                     onSelect: { remote.press(.center) },
                     onLongStart: { remote.press(.center, .startLong) },
                     onLongEnd: { remote.press(.center, .endLong) },
                     diameter: min(g.size.width, g.size.height))
                    .frame(width: g.size.width, height: g.size.height)
            }
        case .volume:
            VolumeWidget(up: { remote.press(.volUp) }, down: { remote.press(.volDown) })
        case .shortcuts:
            ShortcutsStrip(onEdit: openShortcuts, editing: editing)
        case .app:
            AppWidget(appID: item.appID)
        case .keyboard:
            KeyTile(symbol: "keyboard", action: openKeyboard)
        case .boost:
            BoostTile()
        case .screenshot:
            ScreenshotTile()
        case .power:
            KeyTile(symbol: "power", tint: Color(red: 1, green: 0.35, blue: 0.35)) {
                NotificationCenter.default.post(name: .powerTapped, object: nil)
            }
        default:
            if let k = item.kind.key {
                KeyTile(symbol: item.kind.symbol, repeats: item.kind.repeats) { remote.press(k) }
            }
        }
    }
}

/// Volume rocker that fills its frame – vertical or horizontal by shape.
struct VolumeWidget: View {
    let up: () -> Void
    let down: () -> Void

    var body: some View {
        GeometryReader { g in
            let vertical = g.size.height >= g.size.width
            let m = min(g.size.width, g.size.height)
            let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                if vertical {
                    half("plus", up, m)
                    divider(vertical, m)
                    half("minus", down, m)
                } else {
                    half("minus", down, m)
                    divider(vertical, m)
                    half("plus", up, m)
                }
            }
            .background(RoundedRectangle(cornerRadius: m / 2, style: .continuous).fill(Theme.button))
            .clipShape(RoundedRectangle(cornerRadius: m / 2, style: .continuous))
        }
    }

    private func divider(_ vertical: Bool, _ m: CGFloat) -> some View {
        Rectangle().fill(Color.white.opacity(0.08))
            .frame(width: vertical ? m * 0.4 : 1, height: vertical ? 1 : m * 0.4)
    }

    private func half(_ symbol: String, _ action: @escaping () -> Void, _ m: CGFloat) -> some View {
        PressButton(repeats: true, action: action) { pressed in
            ZStack {
                Rectangle().fill(pressed ? Theme.buttonPressed : Color.clear)
                Image(systemName: symbol)
                    .font(.system(size: max(14, m * 0.3), weight: .bold))
                    .foregroundStyle(Theme.glyph)
            }
        }
    }
}

/// One app as its own widget.
struct AppWidget: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    let appID: UUID?

    var body: some View {
        GeometryReader { g in
            if let s = store.shortcuts.first(where: { $0.id == appID }) {
                let labelH: CGFloat = store.showAppNames ? 18 : 0
                let maxH = g.size.height - labelH - 4
                let maxWAsH = store.tileShape == .banner ? g.size.width * 9 / 16 : g.size.width
                let size = max(24, min(maxH, maxWAsH))
                Button {
                    Haptics.click()
                    AppLauncher.shared.request(s)
                } label: {
                    AppTile(shortcut: s, size: size, showName: store.showAppNames, shape: store.tileShape)
                }
                .buttonStyle(TileStyle())
                .frame(width: g.size.width, height: g.size.height)
            } else {
                RoundedRectangle(cornerRadius: 16).fill(Theme.button)
                    .overlay(Image(systemName: "questionmark").foregroundStyle(.secondary))
            }
        }
    }
}

/// One-tap RAM/cache cleanup (needs ADB).
struct BoostTile: View {
    @ObservedObject private var m = Maintenance.shared
    @State private var flash: String?

    var body: some View {
        ZStack {
            KeyTile(symbol: m.busy ? "hourglass" : "sparkles", tint: Color(red: 0.55, green: 0.8, blue: 1)) {
                guard Store.shared.useADB else { flash = "הפעל ADB"; clear(); return }
                Task {
                    await m.clean()
                    flash = m.lastResult.map { $0.replacingOccurrences(of: "שוחררו ", with: "+") }
                    clear()
                }
            }
            if let f = flash {
                Text(f)
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Capsule().fill(Color.green.opacity(0.85)))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .offset(y: -6)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
            }
        }
    }

    private func clear() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { flash = nil }
    }
}

struct ScreenshotTile: View {
    @State private var shot: UIImage?
    @State private var show = false

    var body: some View {
        KeyTile(symbol: "camera.viewfinder") {
            guard Store.shared.useADB else { return }
            Task {
                shot = await Maintenance.shared.screenshot()
                show = shot != nil
            }
        }
        .sheet(isPresented: $show) {
            if let shot { ScreenshotView(image: shot) }
        }
    }
}
