import SwiftUI

/// Trakt + TMDB setup for "now playing" (Nuvio scrobbles to Trakt).
struct NowPlayingSettings: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @ObservedObject private var np = NowPlaying.shared
    @State private var code: (String, String)?
    @State private var loggingIn = false

    var body: some View {
        Form {
            Section {
                Toggle("הצג \"מתנגן עכשיו\"", isOn: $store.nowPlaying)
            } footer: {
                Text("מציג למעלה את מה שמתנגן ב-Nuvio עם פוסטר. לחיצה עליו פותחת תקציר בעברית.")
            }

            Section {
                TextField("Client ID", text: $store.traktClientID)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
                SecureField("Client Secret", text: $store.traktSecret)
                    .environment(\.layoutDirection, .leftToRight)
                if store.traktAccess.isEmpty {
                    Button {
                        loggingIn = true
                        Task {
                            _ = await np.traktLogin { user, url in code = (user, url) }
                            code = nil
                            loggingIn = false
                        }
                    } label: {
                        HStack {
                            Label("התחברות ל-Trakt", systemImage: "person.badge.key")
                            if loggingIn { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(loggingIn || store.traktClientID.isEmpty || store.traktSecret.isEmpty)
                } else {
                    Label("מחובר ל-Trakt", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    Button("התנתקות", role: .destructive) { np.traktLogout() }
                }
                if let code {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("היכנס לכתובת והקלד את הקוד:")
                        Link(code.1, destination: URL(string: code.1) ?? URL(string: "https://trakt.tv/activate")!)
                        Text(code.0)
                            .font(.system(size: 30, weight: .bold, design: .monospaced))
                            .textSelection(.enabled)
                            .environment(\.layoutDirection, .leftToRight)
                        Button("העתק קוד") { UIPasteboard.general.string = code.0 }
                    }
                    .padding(.vertical, 4)
                }
                if !np.traktStatus.isEmpty {
                    Text(np.traktStatus).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Trakt – מה מתנגן")
            } footer: {
                Text("1. ב-trakt.tv ← Settings ← Your API Apps ← New Application. שם: TVRemote, Redirect uri: urn:ietf:wg:oauth:2.0:oob. העתק לכאן את ה-Client ID וה-Client Secret.\n2. לחץ \"התחברות ל-Trakt\" ואשר בדפדפן.\n3. ב-Nuvio בטלוויזיה: הגדרות ← אינטגרציות ← Trakt – התחבר לאותו חשבון.")
            }

            Section {
                SecureField("TMDB API Key או Read Access Token", text: $store.tmdbKey)
                    .environment(\.layoutDirection, .leftToRight)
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
