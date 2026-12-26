import SwiftUI

/// Search box like the one at the bottom of iOS apps: the small ✕ inside clears the text,
/// and while typing a round ✕ beside it puts the keyboard away.
struct BottomSearchField: View {
    let prompt: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var loading = false
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                TextField(prompt, text: $text)
                    .focused(focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit(onSubmit)
                if loading { ProgressView() }
                if !text.isEmpty {
                    Button {
                        Haptics.click()
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(.secondary)
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("ניקוי הטקסט")
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .frame(height: 52)
            .glassKey(Capsule())
            .contentShape(Capsule())
            .onTapGesture { focused.wrappedValue = true }

            if focused.wrappedValue {
                Button {
                    Haptics.click()
                    focused.wrappedValue = false
                } label: { RoundX() }
                .buttonStyle(TileStyle())
                .accessibilityLabel("הורדת המקלדת")
                .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: focused.wrappedValue)
    }
}

struct RoundX: View {
    var body: some View {
        Image(systemName: "xmark")
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 52, height: 52)
            .glassKey(Circle())
    }
}
