import ActivityKit
import SwiftUI
import AuthenticationServices

/// Trakt + TMDB setup for "now playing" (Nuvio scrobbles to Trakt).
struct NowPlayingSettings: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @ObservedObject private var np = NowPlaying.shared
    @State private var loggingIn = false
    @Environment(\.webAuthenticationSession) private var webAuth

    var body: some View {
        Form {
            Section {
                Toggle("הצג \"מתנגן עכשיו\"", isOn: $store.nowPlaying)
            } footer: {
                Text("מציג למעלה את מה שמתנגן בטלוויזיה, גם שירים מ„מתנגן”. ⓘ מופיע כשיש תקציר. Netflix לא אומרת מה מתנגן בה, אז שם לוחצים על הכרטיס ובוחרים.")
            }

            Section {
                Toggle("הצגה גם מחוץ לאפליקציה", isOn: $store.nowPlayingCenter)
                if store.nowPlayingCenter {
                    Picker("באי הדינמי", selection: $store.islandEndTime) {
                        Text("שעת סיום").tag(true)
                        Text("כרטיס נגן").tag(false)
                    }
                    if store.islandEndTime {
                        Picker("באי הקטן", selection: $store.islandShowsLeft) {
                            Text("מתי נגמר").tag(false)
                            Text("כמה נשאר").tag(true)
                        }
                        Toggle("האי נפתח שתי דקות לפני סוף פרק", isOn: $store.islandNudge)
                        if !ActivityAuthorizationInfo().areActivitiesEnabled {
                            Button("האי כבוי בהגדרות האייפון. לחיצה פותחת אותן") {
                                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                            }
                            .foregroundStyle(.orange)
                        } else if let t = Island.shared.trouble {
                            Text("האייפון סירב לפתוח את האי: \(t)").font(.footnote).foregroundStyle(.orange)
                        }
                    }
                }
            } footer: {
                Text("סרטים וסדרות בלבד. שיר מוצג כבר על ידי אפליקציית המוזיקה. שעת סיום: באי הדינמי ובמסך הנעילה, עם כפתורי שליטה. כרטיס נגן: הכרטיס של אפל, גם במרכז הבקרה, אבל עם נקודות במקום שעה, והוא עוצר מוזיקה באייפון. שניהם משאירים את השלט פעיל ברקע.")
            }

            Section {
                TextField("Client ID", text: $store.traktClientID)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
                if store.traktAccess.isEmpty {
                    Button {
                        loggingIn = true
                        np.traktStatus = ""
                        Task {
                            if let err = await Trakt.login(using: webAuth) {
                                np.traktStatus = err
                            } else {
                                np.traktStatus = "מחובר ל-Trakt ✓"
                                await MovieLibrary.shared.rebuild()
                            }
                            loggingIn = false
                        }
                    } label: {
                        HStack {
                            Label("התחברות ל-Trakt", systemImage: "person.badge.key")
                            if loggingIn { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(loggingIn || store.traktClientID.isEmpty)
                } else {
                    Label("מחובר ל-Trakt", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    Button("התנתקות", role: .destructive) { np.traktLogout() }
                }
                if !np.traktStatus.isEmpty {
                    Text(np.traktStatus).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Trakt – מה מתנגן")
            } footer: {
                Text("1. באפליקציה שלך ב-developer.trakt.tv ← Settings: בשדה Redirect URI כתוב בדיוק tvremote://trakt ושמור.\n2. העתק לכאן את ה-Client ID (אין צורך ב-Secret).\n3. לחץ \"התחברות ל-Trakt\" ואשר.\n4. ב-Nuvio בטלוויזיה: הגדרות ← אינטגרציות ← Trakt – התחבר לאותו חשבון.")
            }

            Section {
                TextField("TMDB API Key", text: $store.tmdbKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote.monospaced())
                    .environment(\.layoutDirection, .leftToRight)
                    .onSubmit { Task { await MovieLibrary.shared.rebuild() } }
                if store.tmdbKey == Store.builtInTMDBKey {
                    Label("המפתח שלך מובנה באפליקציה ✓", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                }
            } header: {
                Text("TMDB – פוסטר ותקציר בעברית")
            } footer: {
                Text("רשות, אבל מומלץ: נותן פוסטר איכותי, שם ותקציר בעברית. מקבלים בחינם ב-themoviedb.org ← Settings ← API.")
            }

            if store.nowPlaying {
                Section {
                    Button("בדוק עכשיו") { Task { await np.refresh(remote: remote) } }
                    if let item = np.item {
                        NowPlayingBar(item: item)
                    }
                }
            }
        }
        .navigationTitle("מתנגן עכשיו")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// ADB setup – lets the remote open apps installed from the internet.
struct ADBSettings: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var adb = ADB.shared
    @State private var testing = false
    @State private var apps: [String] = []

    var body: some View {
        Form {
            Section {
                Toggle("פתיחת אפליקציות דרך ADB", isOn: $store.useADB)
                HStack {
                    Text("מצב")
                    Spacer()
                    Text(stateText).foregroundStyle(stateColor)
                }
                Button {
                    guard let host = store.defaultDevice?.host else { return }
                    testing = true
                    Task {
                        apps = await ADB.shared.installedPackages(host: host)
                        testing = false
                    }
                } label: {
                    HStack {
                        Label("התחבר ובדוק", systemImage: "bolt.horizontal.circle")
                        if testing { Spacer(); ProgressView() }
                    }
                }
                .disabled(testing || store.defaultDevice == nil)
            } footer: {
                Text("אפליקציות שהותקנו מהאינטרנט (כמו Plus ומדיה בוקס) לא נפתחות דרך החנות של Google. עם ADB השלט פותח כל אפליקציה ישירות, ויכול גם לזהות מה מתנגן.")
            }

            Section("הפעלה בסטרימר (פעם אחת)") {
                Text("1. הגדרות ← העדפות מכשיר ← מידע ← לחץ 7 פעמים על \"Build\" עד שמופיע \"אתה מפתח\".")
                Text("2. הגדרות ← העדפות מכשיר ← אפשרויות למפתחים ← הפעל \"ניפוי באגים ב-USB\" (USB debugging).")
                Text("3. כאן: לחץ \"התחבר ובדוק\". בטלוויזיה תופיע הודעה – סמן \"אפשר תמיד מהמחשב הזה\" ולחץ אישור.")
            }
            .font(.callout)

            if !apps.isEmpty {
                Section("אפליקציות שהותקנו (\(apps.count))") {
                    ForEach(apps, id: \.self) { p in
                        Text(p).font(.footnote.monospaced())
                            .environment(\.layoutDirection, .leftToRight)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("ADB")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var stateText: String {
        switch adb.state {
        case .off: return "לא מחובר"
        case .connecting: return "מתחבר…"
        case .waitingApproval: return "אשר בטלוויזיה"
        case .ready: return "מחובר ✓"
        case .failed(let m): return m
        }
    }

    private var stateColor: Color {
        switch adb.state {
        case .ready: return .green
        case .waitingApproval: return .orange
        case .failed: return .red
        default: return .secondary
        }
    }
}

/// Pick an installed app (via ADB) as the package of a shortcut.
struct InstalledAppsPicker: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let onPick: (String) -> Void
    @State private var apps: [String] = []
    @State private var loading = true
    @State private var filter = ""

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    HStack { ProgressView(); Text("טוען מהסטרימר… (אם מופיעה הודעה בטלוויזיה – אשר)") }
                } else if apps.isEmpty {
                    Text("לא הצלחתי לקבל את הרשימה. בדוק שה-ADB מופעל (הגדרות ← ADB).")
                        .foregroundStyle(.secondary)
                }
                ForEach(apps.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }, id: \.self) { p in
                    Button {
                        onPick(p)
                        dismiss()
                    } label: {
                        Text(p).font(.callout.monospaced())
                            .environment(\.layoutDirection, .leftToRight)
                    }
                }
            }
            .searchable(text: $filter)
            .navigationTitle("אפליקציות בסטרימר")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("סגירה") { dismiss() } } }
            .task {
                if let host = store.defaultDevice?.host {
                    apps = await ADB.shared.installedPackages(host: host)
                }
                loading = false
            }
        }
        .preferredColorScheme(.dark)
    }
}
