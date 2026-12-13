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
    @ObservedObject private var recent = RecentTitles.shared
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
                        if !query.isEmpty {
                            Button {
                                query = ""
                                results = []
                                focused = true
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                } footer: {
                    if store.tmdbKey.isEmpty {
                        Text("בלי מפתח TMDB החיפוש עובד רק באנגלית. הוסף מפתח בהגדרות ← מתנגן עכשיו כדי לחפש בעברית.")
                    }
                }
                if results.isEmpty && query.isEmpty && !recent.items.isEmpty {
                    Section {
                        ForEach(recent.items) { m in
                            Button { play(m) } label: { recentRow(m) }
                        }
                        .onDelete { recent.remove(at: $0) }
                    } header: {
                        HStack {
                            Text("חיפושים אחרונים")
                            Spacer()
                            Button("נקה") { recent.clear() }
                                .font(.subheadline)
                        }
                    } footer: {
                        Text("לחיצה מפעילה שוב. החלק שמאלה כדי למחוק.")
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
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 40))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
            .navigationTitle("חיפוש סרט")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("סגירה") { dismiss() } } }
            .onAppear { focused = true }
        }
        .preferredColorScheme(.dark)
    }

    private func recentRow(_ m: MediaMatch) -> some View {
        HStack(spacing: 14) {
            Poster(url: m.poster)
                .frame(width: 54, height: 81)
                .clipShape(RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 6) {
                if let logo = m.logo {
                    AsyncImage(url: logo) { img in
                        img.resizable().aspectRatio(contentMode: .fit)
                    } placeholder: {
                        Text(m.title).font(.headline).foregroundStyle(.primary)
                    }
                    .frame(maxWidth: 170, maxHeight: 44, alignment: .leading)
                } else {
                    Text(m.title).font(.headline).foregroundStyle(.primary)
                }
                Text([m.year, m.type == "series" ? "סדרה" : "סרט"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if playing == m.id { ProgressView() } else {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Color.accentColor)
            }
        }
    }

    private func run() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        loading = true
        Task {
            results = await MediaLauncher.search(query)
            loading = false
        }
    }

    private func play(_ m: MediaMatch) {
        playing = m.id
        MovieLibrary.shared.addFavorite(m)   // next time Siri knows it by name
        RecentTitles.shared.add(m)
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
                if store.siriAutoPlay && store.useADB {
                    Toggle("לזהות את כפתור \"נגן\" במסך (מומלץ)", isOn: $store.playRescue)
                }
                if store.siriAutoPlay && !(store.useADB && store.playRescue) {
                    VStack(alignment: .leading) {
                        Text("המתנה לפני \"נגן\" כש-Nuvio סגור: \(Int(store.siriDelayCold)) שנ׳")
                        Slider(value: $store.siriDelayCold, in: 3...20, step: 1)
                        Text("כש-Nuvio כבר פתוח: \(Int(store.siriDelayWarm)) שנ׳")
                        Slider(value: $store.siriDelayWarm, in: 1...12, step: 1)
                    }
                }
            } footer: {
                Text("השלט פותח את דף הסרט ב-Nuvio (בלי לסגור אותו). עם זיהוי במסך הוא מחכה שכפתור \"נגן\" יופיע – גם אם הדף נטען לאט – ולוחץ. בלי זיהוי הוא לוחץ אחרי ההמתנה שנקבעה. כדי ש-Nuvio לא ישאל \"מי צופה?\": ב-Nuvio ← הגדרות ← מתקדם ← \"זכירת הפרופיל האחרון\".")
            }

            Section {
                phrase("היי סירי, בדיקת קול עם שלט", "בדיקה: אם סירי עונה \"השלט שומע אותך ✓\" – סירי מגיעה לאפליקציה בעברית.")
                phrase("היי סירי, שלט הקרנה דדפול שתיים", "ניסיוני: משפט אחד לסרט שברשימה. אפשר גם \"שלט תקרין את …\". לא \"תפעילי…\" – את זה Apple Music לוקחת.")
                phrase("היי סירי, תפעילי סרט", "הקיצור האישי שלך – עובד לכל שם.")
                phrase("היי סירי, שלט פתח את Nuvio", "פותח כל אפליקציה מהגישה המהירה.")
                phrase("היי סירי, שלט נגן/השהה", "גם: הדלקה/כיבוי, בית, חזרה, השתקה, הגבר, הנמך.")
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
                Text("לחיצה אחת ושם הסרט – בלי שאלות:\n1. \"קיצורים\" ← ＋ ← הוסף פעולה ← \"הכתבת טקסט\" (Dictate Text).\n2. הוסף פעולה ← \"שלט\" ← \"הפעל סרט ב-Nuvio\" ← בשדה הכחול בחר \"טקסט מוכתב\".\n3. תן שם לקיצור, למשל \"סרט בטלוויזיה\".\n4. הגדרות האייפון ← כפתור הפעולה ← קיצור ← בחר אותו (או: נגישות ← מגע ← הקשה מאחור).\nמעכשיו: לוחצים על כפתור הפעולה ואומרים רק \"דדפול שתיים\".")
                    .font(.callout)
            } header: {
                Text("כפתור הפעולה – לכל סרט")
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
