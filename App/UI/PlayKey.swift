import SwiftUI

/// The white play key. A tap plays on the TV; held for three seconds it opens the title in Nuvio on this phone.
/// While it is held a shade fills it, so that it is clear something is on its way. Let go early and nothing happens.
struct PlayKey<Label: View>: View {
    let match: MediaMatch
    let play: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var began: Date?
    @State private var fill: CGFloat = 0
    @State private var wait: Task<Void, Never>?
    @State private var missing = false
    @Environment(\.openURL) private var openURL

    private static var hold: Double { 3 }

    var body: some View {
        Button {
            // A press that was already on its way to the phone is not a tap.
            if let began, Date().timeIntervalSince(began) > 0.7 { return }
            Haptics.click()
            play()
        } label: {
            label()
                .overlay {
                    GeometryReader { g in
                        Rectangle().fill(Color(red: 0.49, green: 0.3, blue: 1).opacity(0.38)).frame(width: g.size.width * fill)
                    }
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                }
        }
        .buttonStyle(Pressed(changed: pressed))
        .accessibilityAction(named: "פתיחה ב-Nuvio באייפון") { onPhone() }
        .alert("Nuvio לא נפתח", isPresented: $missing) {
            Button("סגירה", role: .cancel) {}
        } message: {
            Text("צריך שהאפליקציה Nuvio תהיה מותקנת באייפון.")
        }
        .onDisappear { wait?.cancel() }
    }

    private func pressed(_ down: Bool) {
        wait?.cancel()
        guard down else {
            withAnimation(.easeOut(duration: 0.2)) { fill = 0 }
            return
        }
        began = Date()
        wait = Task {
            // A plain tap shows nothing.
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.linear(duration: Self.hold - 0.35)) { fill = 1 }
            for _ in 0..<2 {
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled else { return }
                Haptics.tick()
            }
            try? await Task.sleep(nanoseconds: UInt64((Self.hold - 0.35 - 1.8) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            onPhone()
            withAnimation(.easeOut(duration: 0.3)) { fill = 0 }
        }
    }

    private func onPhone() {
        guard let url = URL(string: match.nuvioLink) else { return }
        Haptics.strong()
        openURL(url) { if !$0 { missing = true } }
    }

    private struct Pressed: ButtonStyle {
        let changed: (Bool) -> Void
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .onChange(of: configuration.isPressed) { _, down in changed(down) }
        }
    }
}
