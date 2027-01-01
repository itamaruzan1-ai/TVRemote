import SwiftUI

/// Every app on the streamer, to open one that has no shortcut. Rarely needed, so it lives in the settings.
struct OpenAppPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @ObservedObject private var icons = PackageIcons.shared
    @State private var apps: [String]?
    @State private var names = UserDefaults.standard.dictionary(forKey: "appNames") as? [String: String] ?? [:]
    @State private var opened: String?
    @State private var silent = false
    @State private var text = ""

    private static let known = [MediaLauncher.popcorn: "פופקורן", "com.ozan.lyricstv": "מתנגן", "com.nuvio.tv": "Nuvio", "com.nuvio.app": "Nuvio", "com.android.vending": "Google Play",
                                "com.google.android.youtube.tv": "YouTube", "com.netflix.ninja": "Netflix", "com.android.tv.settings": "הגדרות הסטרימר",
                                "com.teamsmart.videomanager.tv": "SmartTube", "com.google.android.apps.mediashell": "Chromecast", "com.google.android.play.games": "Google Play Games"]

    private func name(_ p: String) -> String {
        if let s = store.shortcut(forPackage: p) { return s.name }
        if let n = Self.known[p] ?? names[p] { return n }
        // "com.stremio.one" is Stremio: the last word alone often says nothing.
        let dull: Set<String> = ["com", "org", "net", "tv", "app", "android", "one", "main", "mobile", "google", "apps", "player", "androidtv"]
        let w = p.split(separator: ".").map(String.init)
        return (w.last { !dull.contains($0.lowercased()) } ?? p).capitalized
    }
    private var list: [String] {
        (apps ?? []).filter { text.isEmpty || name($0).localizedCaseInsensitiveContains(text) || $0.localizedCaseInsensitiveContains(text) }
            .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }

    var body: some View {
        List {
            if !store.useADB {
                Text("כדי לראות מה מותקן צריך להפעיל ADB: הגדרות ← חיבור ADB.").foregroundStyle(.secondary)
            } else if silent {
                Section {
                    Text("הסטרימר לא ענה.").foregroundStyle(.secondary)
                    Button("לנסות שוב") { Task { await load() } }
                }
            } else if apps == nil {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            } else {
                ForEach(list, id: \.self) { p in
                    Button { open(p) } label: {
                        HStack(spacing: 14) {
                            Group {
                                if let i = icons.image(for: p) { Image(uiImage: i).resizable().aspectRatio(contentMode: .fit) } else {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(white: 0.2))
                                        .overlay { Text(String(name(p).prefix(1))).font(.headline).foregroundStyle(.white.opacity(0.8)) }
                                }
                            }
                            .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            Text(name(p)).foregroundStyle(.white)
                            Spacer(minLength: 0)
                            if opened == p { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).transition(.scale.combined(with: .opacity)) }
                        }
                        .contentShape(Rectangle())
                    }
                }
            }
        }
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "חיפוש")
        .navigationTitle("פתיחת אפליקציה")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.easeOut(duration: 0.2), value: opened)
        .task { await load() }
    }

    private func open(_ p: String) {
        Haptics.click()
        remote.open(AppShortcut(name: name(p), link: p, symbol: "app.fill", colorHex: "#2F80ED", package: p))
        opened = p
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if opened == p { opened = nil }
        }
    }

    private func load() async {
        guard store.useADB, let host = store.defaultDevice?.host else { return }
        silent = false
        guard let got = await ADB.shared.openable(host: host) else { if apps == nil { silent = true }; return }
        apps = got
        for p in got where Self.known[p] == nil && names[p] == nil && store.shortcut(forPackage: p) == nil {
            guard !Task.isCancelled else { return }
            if let r = await IconService.lookup(package: p) {
                names[p] = r.name
                UserDefaults.standard.set(names, forKey: "appNames")
            }
        }
    }
}
