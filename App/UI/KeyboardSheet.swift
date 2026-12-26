import SwiftUI

/// Typing here appears on the TV letter by letter.
struct KeyboardSheet: View {
    @EnvironmentObject var remote: RemoteSession
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var typing: LiveTyping?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 14) {
            Text("הקלדה בטלוויזיה").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    TextField("מה לכתוב?", text: $text)
                        .focused($focused)
                        .submitLabel(.search)
                        .onSubmit { typing?.submit(); focused = true }
                    if !text.isEmpty || !(remote.fieldText ?? "").isEmpty {
                        Button {
                            Haptics.click()
                            if remote.fieldText == nil { remote.clearText() }
                            text = ""
                            typing?.type("")
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 19))
                                .foregroundStyle(.secondary)
                                .frame(width: 36, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("ניקוי הכל")
                    }
                }
                .padding(.leading, 18)
                .padding(.trailing, 8)
                .frame(height: 52)
                .glassKey(Capsule())
                Button { dismiss() } label: { RoundX() }
                    .buttonStyle(TileStyle())
                    .accessibilityLabel("סגירה")
            }
        }
        .padding(20)
        .preferredColorScheme(.dark)
        .onAppear {
            text = remote.fieldText ?? ""
            typing = LiveTyping(remote: remote)
            focused = true
        }
        .onChange(of: text) { _, new in typing?.type(new) }
    }
}
