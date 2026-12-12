import SwiftUI

struct KeyboardSheet: View {
    @EnvironmentObject var remote: RemoteSession
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("מקלדת").font(.headline)
                Spacer()
                Button("סגירה") { dismiss() }
            }
            Text("הקלדה עובדת כששדה טקסט פתוח בטלוויזיה (למשל חיפוש)")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 10) {
                TextField("מה לחפש?", text: $text)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                Button(action: send) {
                    Image(systemName: "paperplane.fill")
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(Color.accentColor))
                        .foregroundStyle(.white)
                }
            }

            HStack(spacing: 12) {
                SmallKey(symbol: "delete.left", repeats: true) { remote.press(.del) }
                SmallKey(symbol: "return") { remote.press(.enter) }
                SmallKey(symbol: "magnifyingglass") { remote.press(.search) }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(20)
        .preferredColorScheme(.dark)
        .onAppear { focused = true }
    }

    private func send() {
        remote.sendText(text)
        text = ""
    }
}
