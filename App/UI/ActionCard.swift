import SwiftUI

/// Our own confirmation: a card that springs up from the bottom, near the thumb.
extension View {
    func actionCard<Card: View>(isPresented: Binding<Bool>, @ViewBuilder card: @escaping () -> Card) -> some View {
        modifier(ActionCardPresenter(isPresented: isPresented, card: card))
    }
}

private struct ActionCardPresenter<Card: View>: ViewModifier {
    @Binding var isPresented: Bool
    let card: () -> Card
    @State private var drag: CGFloat = 0

    func body(content: Content) -> some View {
        content.overlay {
            ZStack(alignment: .bottom) {
                if isPresented {
                    Color.black.opacity(0.6)
                        .ignoresSafeArea()
                        .onTapGesture { isPresented = false }
                        .transition(.opacity)
                    card()
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.top, 26)
                        .padding(.bottom, 16)
                        .background {
                            RoundedRectangle(cornerRadius: 36, style: .continuous).fill(Color(white: 0.12))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 36, style: .continuous)
                                .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.05)],
                                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                        .offset(y: max(0, drag))
                        .gesture(
                            DragGesture(minimumDistance: 8)
                                .onChanged { drag = $0.translation.height }
                                .onEnded { v in
                                    if v.translation.height > 70 { isPresented = false }
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { drag = 0 }
                                }
                        )
                        .environment(\.layoutDirection, .rightToLeft)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .onAppear { Haptics.tap() }
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.76), value: isPresented)
        }
    }
}

/// Parts of a card enter one after the other.
private struct RiseIn: ViewModifier {
    let order: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown ? 1 : 0.82)
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 16)
            .onAppear {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.68).delay(0.07 + Double(order) * 0.055)) { shown = true }
            }
    }
}

extension View {
    func riseIn(_ order: Int) -> some View { modifier(RiseIn(order: order)) }
}

struct CardTitle: View {
    let title: String
    var message: String?

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.title3.weight(.bold)).foregroundStyle(.white)
            if let message {
                Text(message).font(.subheadline).foregroundStyle(.white.opacity(0.6))
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct CardButton: View {
    let title: String
    var primary = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.click()
            action()
        } label: {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(primary ? Color.black : .white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Capsule().fill(primary ? Color.white : Color.white.opacity(0.1)))
        }
        .buttonStyle(TileStyle())
    }
}

/// Question with "yes" and "cancel" side by side.
struct ConfirmCard<Icon: View>: View {
    let title: String
    var message: String?
    let confirm: String
    let onConfirm: () -> Void
    let onCancel: () -> Void
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        VStack(spacing: 18) {
            icon().riseIn(0)
            CardTitle(title: title, message: message).riseIn(1)
            HStack(spacing: 10) {
                CardButton(title: confirm, primary: true, action: onConfirm)
                CardButton(title: "ביטול", action: onCancel)
            }
            .riseIn(2)
        }
    }
}

struct PowerCard: View {
    let name: String
    let canReboot: Bool
    let off: () -> Void
    let reboot: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            CardTitle(title: name).riseIn(0)
            HStack(spacing: 12) {
                tile("כיבוי", "power", Color(red: 1, green: 0.27, blue: 0.23), off).riseIn(1)
                if canReboot { tile("הפעלה מחדש", "arrow.clockwise", Color(red: 1, green: 0.62, blue: 0.04), reboot).riseIn(2) }
            }
            CardButton(title: "ביטול", action: cancel).riseIn(3)
        }
    }

    private func tile(_ title: String, _ symbol: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button {
            Haptics.strong()
            action()
        } label: {
            VStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 62, height: 62)
                    .background(Circle().fill(color.gradient))
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white.opacity(0.07)))
        }
        .buttonStyle(TileStyle())
    }
}

/// The app you leave → the app you open.
struct SwitchIcons: View {
    let from: AppShortcut?
    let to: AppShortcut
    @State private var go = false

    var body: some View {
        HStack(spacing: 18) {
            Group {
                if let from { AppIconView(shortcut: from, height: 58) } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.12))
                        .frame(width: 58, height: 58)
                        .overlay(Image(systemName: "app.fill").foregroundStyle(.white.opacity(0.5)))
                }
            }
            .opacity(0.55)
            Image(systemName: "chevron.left")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white.opacity(0.7))
                .offset(x: go ? -5 : 5)
                .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: go)
            AppIconView(shortcut: to, height: 70)
        }
        .onAppear { go = true }
    }
}
