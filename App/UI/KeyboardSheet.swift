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
            HStack {
                Text("הקלדה בטלוויזיה").font(.headline)
                Spacer()
                Button("סגירה") { dismiss() }
            }
            HStack(spacing: 10) {
                TextField("מה לכתוב?", text: $text)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { typing?.submit(); focused = true }
                    .padding(.horizontal, 16)
                    .frame(height: 50)
                    .glassKey(Capsule())
                Button {
                    Haptics.click()
                    if text.isEmpty && remote.fieldText == nil { remote.clearText() }
                    text = ""
                    typing?.type("")
                } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 50, height: 50)
                        .glassKey(Circle())
                }
                .accessibilityLabel("ניקוי הכל")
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
