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
    @State private var starred = Set<String>()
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
                            Button {
                                MovieLibrary.shared.addFavorite(m)
                                starred.insert(m.id)
                            } label: {
                                Image(systemName: starred.contains(m.id) || MovieLibrary.shared.isFavorite(m) ? "mic.fill" : "mic.badge.plus")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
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
    @ObservedObject private var library = MovieLibrary.shared
    @State private var showSearch = false

    var body: some View {
        Form {
            Section {
                Button { showSearch = true } label: {
                    Label("חיפוש והפעלה של סרט עכשיו", systemImage: "magnifyingglass")
                }
                Toggle("ללחוץ \"נגן\" אוטומטית אחרי הפתיחה", isOn: $store.siriAutoPlay)
                if store.siriAutoPlay && !store.useADB {
                    VStack(alignment: .leading) {
                        Text("המתנה לפני \"נגן\" כש-Nuvio סגור: \(Int(store.siriDelayCold)) שנ׳")
                        Slider(value: $store.siriDelayCold, in: 5...20, step: 1)
                        Text("כש-Nuvio כבר פתוח: \(Int(store.siriDelayWarm)) שנ׳")
                        Slider(value: $store.siriDelayWarm, in: 2...12, step: 1)
                    }
                }
            } footer: {
                Text("השלט פותח את דף הסרט ב-Nuvio ולוחץ \"נגן\". עם ADB הוא מחכה עד שכפתור ההפעלה באמת מופיע על המסך (הכי אמין). בלי ADB הוא מחכה את הזמן שנקבע כאן.")
            }

            Section {
                phrase("היי סירי, תפעילי לוקי בנוביו", "משפט אחד לכל סרט/סדרה שברשימה של סירי. אפשר גם \"בשלט\". לא להגיד \"בטלוויזיה\" – את המילה הזו סירי לוקחת לעצמה (Apple TV).")
                phrase("היי סירי, תפעילי סרט", "קיצור אישי (הוראות למטה): סירי שואלת \"איזה סרט?\" ואומרים כל שם.")
                phrase("היי סירי, פתח את Nuvio בשלט", "פותח כל אפליקציה מהגישה המהירה.")
                phrase("היי סירי, נגן/השהה בשלט", "גם: הדלקה/כיבוי, בית, חזרה, השתקה, הגבר, הנמך.")
            } header: {
                Text("מה להגיד לסירי")
            }

            Section {
                LabeledContent("סרטים וסדרות ברשימה", value: "\(library.all.count)")
                Button {
                    Task { await library.rebuild() }
                } label: {
                    HStack {
                        Label("רענון הרשימה עכשיו", systemImage: "arrow.clockwise")
                        if library.building { Spacer(); ProgressView() }
                    }
                }
                .disabled(library.building)
            } header: {
                Text("הרשימה של סירי")
            } footer: {
                Text("כדי שסירי תבין שם בלי לשאול, הוא צריך להיות ברשימה. היא נבנית אוטומטית (בעברית ובאנגלית) מ: סרטים וסדרות פופולריים ומוכרים מכל הזמנים (צריך מפתח TMDB), מה שצפית בו ורשימת הצפייה שלך ב-Trakt, וכל מה שהוספת עם 🎤 בחיפוש. מתרעננת לבד כל 3 ימים.")
            }

            Section {
                Text("1. אפליקציית \"קיצורים\" ← ＋ (קיצור חדש).\n2. \"הוסף פעולה\" ← חפש \"שלט\" ← בחר \"הפעל סרט ב-Nuvio\".\n3. לחץ על השדה הכחול \"סרט או סדרה\" ← בחר \"שאל בכל פעם\".\n4. למעלה, לחץ על שם הקיצור ← \"שינוי שם\" ← כתוב: תפעילי סרט.\n\nמעכשיו: \"היי סירי, תפעילי סרט\" ← סירי: \"איזה סרט או סדרה להפעיל?\" ← \"לוקי\". עובד לכל שם, גם כזה שלא ברשימה.\n\nלסרט קבוע במשפט אחד: אותו דבר, אבל בשלב 3 בוחרים את הסרט, ובשלב 4 קוראים לקיצור למשל \"תפעילי לוקי\".")
                    .font(.callout)
            } header: {
                Text("קיצור אישי – הכי אמין")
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
