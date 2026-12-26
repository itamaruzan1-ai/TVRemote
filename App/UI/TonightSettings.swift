import SwiftUI

/// Which kind of title stands in each place of the home screen widget.
struct TonightSettings: View {
    @AppStorage(TonightSource.key) private var saved = TonightSource.usual
    @State private var shown: [WidgetBoard.Title] = []
    @State private var busy = false

    private var places: [TonightSource] { TonightSource.places(saved) }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { i in
                        Group {
                            if !busy, i < shown.count, let url = shown[i].poster {
                                Poster(url: url, points: 110)
                            } else {
                                Shimmer(corner: 14)
                            }
                        }
                        .aspectRatio(2 / 3, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(.vertical, 6)
                .animation(.easeOut(duration: 0.3), value: busy)
            }

            Section {
                row("ימין", 0)
                row("אמצע", 1)
                row("שמאל", 2)
            } footer: {
                Text("החץ בווידג׳ט מחליף את שלושתם, וכל מקום נשאר מהסוג שלו. אם אין מספיק כותרים מסוג מסוים, מוצג שם אחד מהמובילים.")
            }

            Section {
                Button("חזרה לברירת המחדל") { saved = TonightSource.usual }
                    .disabled(saved == TonightSource.usual)
            }
        }
        .navigationTitle("ווידג׳ט הערב")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: saved) {
            busy = true
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            let three = await WidgetFeed.shared.placesChanged()
            guard !Task.isCancelled else { return }
            shown = three
            busy = false
        }
    }

    private func row(_ name: String, _ i: Int) -> some View {
        Picker(name, selection: Binding(get: { places[i] }, set: { new in
            var p = places
            p[i] = new
            saved = p.map(\.rawValue).joined(separator: ",")
        })) {
            ForEach(TonightSource.allCases) { Text($0.title).tag($0) }
        }
    }
}
