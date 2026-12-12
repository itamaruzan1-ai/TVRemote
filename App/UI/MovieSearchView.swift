import SwiftUI
import AVKit

/// Search a movie/series and play it in Nuvio on the TV.
struct MovieSearchView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [MediaMatch] = []
    @State private var loading = false
    @State private var playing: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("שם הסרט או הסדרה", text: $query)
                            .focused($focused)
                            .submitLabel(.search)
                            .onSubmit(run)
                        if loading { ProgressView() }
                    }
                } footer: {
                    if store.tmdbKey.isEmpty {
                        Text("בלי מפתח TMDB החיפוש עובד רק באנגלית. הוסף מפתח בהגדרות ← מתנגן עכשיו כדי לחפש בעברית.")
                    }
                }
                ForEach(results) { m in
                    Button { play(m) } label: {
                        HStack(spacing: 12) {
                            Poster(url: m.poster)
                                .frame(width: 46, height: 69)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(m.title).font(.headline).foregroundStyle(.primary)
                                Text([m.year, m.type == "series" ? "סדרה" : "סרט"].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                                if let o = m.overview, !o.isEmpty {
                                    Text(o).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            Spacer()
                            if playing == m.id { ProgressView() } else {
                                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
            .navigationTitle("הפעלה ב-Nuvio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("סגירה") { dismiss() } } }
            .onAppear { focused = true }
        }
        .preferredColorScheme(.dark)
    }

    private func run() {
        loading = true
        Task {
            results = await MediaLauncher.search(query)
            loading = false
        }
    }

    private func play(_ m: MediaMatch) {
        playing = m.id
        Task {
            await MediaLauncher.play(m)
            playing = nil
            dismiss()
        }
    }
}

struct VideoResultView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false

    var body: some View {
        NavigationStack {
            VideoPlayer(player: AVPlayer(url: url))
                .background(Color.black)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("סגירה") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) { ShareLink(item: url) }
                    ToolbarItem(placement: .bottomBar) {
                        Button(saved ? "נשמר בתמונות ✓" : "שמירה בתמונות") {
                            UISaveVideoAtPathToSavedPhotosAlbum(url.path, nil, nil, nil)
                            saved = true
                        }
                        .disabled(saved)
                    }
                }
        }
        .preferredColorScheme(.dark)
    }
}

/// How to use Siri + the auto-play option.
struct SiriSettings: View {
    @EnvironmentObject var store: Store
    @State private var showSearch = false

    var body: some View {
        Form {
            Section {
                Button { showSearch = true } label: {
                    Label("חיפוש והפעלה של סרט עכשיו", systemImage: "magnifyingglass")
                }
                Toggle("ללחוץ \"נגן\" אוטומטית אחרי הפתיחה", isOn: $store.siriAutoPlay)
            } footer: {
                Text("השלט פותח את דף הסרט ב-Nuvio ולוחץ על \"נגן\". כדי שהסרט יתחיל בלי לבחור מקור: ב-Nuvio ← הגדרות ← Playback ← Auto-play ← \"Auto-play first source\".")
            }

            Section("מה להגיד לסירי") {
                phrase("היי סירי, הפעל סרט בשלט", "סירי תשאל \"איזה סרט?\" – ואז אומרים את השם, למשל \"המיניונים והמפלצות\".")
                phrase("היי סירי, פתח את Nuvio בשלט", "פותח כל אפליקציה מהגישה המהירה.")
                phrase("היי סירי, נגן/השהה בשלט", "גם: הדלקה/כיבוי, בית, חזרה, השתקה, הגבר, הנמך.")
            }

            Section {
                Text("1. פתח את אפליקציית \"קיצורים\" (Shortcuts) ← +.\n2. הוסף פעולה ← חפש \"שלט\" ← \"הפעל סרט ב-Nuvio\".\n3. בשדה \"סרט או סדרה\" כתוב: המיניונים והמפלצות.\n4. שנה את שם הקיצור ל\"תפעילי המיניונים והמפלצות\".\nמעכשיו: \"היי סירי, תפעילי המיניונים והמפלצות\" – בלי שאלות.")
                    .font(.callout)
            } header: {
                Text("משפט אחד לסרט קבוע")
            }
        }
        .navigationTitle("Siri")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSearch) { MovieSearchView() }
    }

    private func phrase(_ p: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("“\(p)”").font(.headline)
            Text(d).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
