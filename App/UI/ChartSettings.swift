import SwiftUI

/// The key for the services' own top tens, and whether it works.
struct ChartSettings: View {
    @AppStorage(TopCharts.keyName) private var key = ""
    @State private var results: [(title: String, text: String, good: Bool)] = []
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                if key.isEmpty {
                    Label("המפתח שלך מובנה באפליקציה ✓", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                }
                TextField("מפתח אחר (רשות)", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote.monospaced())
                    .environment(\.layoutDirection, .leftToRight)
                Link("קבלת מפתח בחינם", destination: URL(string: "https://developers.movieofthenight.com/")!)
            } header: {
                Text("מפתח")
            } footer: {
                Text("אין צורך לעשות כלום. אם המפתח המובנה יפסיק לעבוד, אפשר להוציא חדש באתר ולהדביק כאן. התוכנית החינמית נותנת 1,000 בקשות בחודש, והאפליקציה מבקשת כל דירוג פעם ביום.\nכשאין דירוג מוצגים עשרת החמים עכשיו לפי TMDB.")
            }
            Section {
                Button {
                    check()
                } label: {
                    HStack {
                        Text("בדיקה")
                        Spacer()
                        if busy { ProgressView() }
                    }
                }
                .disabled(busy || TopCharts.key.isEmpty)
                ForEach(results, id: \.title) { r in
                    LabeledContent(r.title) { Text(r.text).foregroundStyle(r.good ? .green : .orange) }
                }
            } footer: {
                Text("הדירוגים: Streaming Availability API מבית Movie of the Night.")
            }
        }
        .navigationTitle("דירוגי הסטרימינג")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: key) { _, _ in
            results = []
            Task { await TopCharts.shared.forget() }
        }
    }

    private func check() {
        busy = true
        results = []
        Task {
            for h in Hub.all where TopCharts.services[h.id] != nil {
                let c = await TopCharts.shared.chart(h.id, movies: true, again: true)
                let good = c?.trouble == nil && !(c?.items.isEmpty ?? true)
                results.append((h.title, good ? "\(c?.items.count ?? 0) כותרים · \(c?.country == "il" ? "ישראל" : "ארה״ב")" : c?.trouble ?? "אין תשובה", good))
            }
            busy = false
        }
    }
}
