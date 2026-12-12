import SwiftUI

struct ShortcutsEditor: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @Environment(\.dismiss) private var dismiss
    @State private var editing: AppShortcut?
    @State private var isNew = false

    var body: some View {
        List {
            Section {
                ForEach(store.shortcuts) { s in
                    Button {
                        isNew = false
                        editing = s
                    } label: {
                        HStack(spacing: 14) {
                            AppTile(shortcut: s, size: 40, showName: false)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).foregroundStyle(.primary)
                                Text(s.link).font(.caption).foregroundStyle(.secondary)
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                            Spacer()
                        }
                    }
                }
                .onMove { store.shortcuts.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { store.shortcuts.remove(atOffsets: $0) }
            } header: {
                Text("קיצורי הדרך שלך")
            } footer: {
                Text("כל הקיצורים מופיעים במסך הראשי, בסדר הזה. אפשר לגרור לשינוי סדר ולהחליק למחיקה. אין הגבלה על מספר הקיצורים.")
            }

            Section {
                Button {
                    isNew = true
                    editing = AppShortcut(name: "", link: "", symbol: "play.rectangle.fill", colorHex: "#2F80ED")
                } label: {
                    Label("קיצור חדש", systemImage: "plus.circle.fill")
                }
                if let pkg = remote.currentApp {
                    Button {
                        isNew = true
                        let name = pkg.split(separator: ".").last.map { $0.capitalized } ?? pkg
                        editing = AppShortcut(name: name, link: pkg, symbol: "play.rectangle.fill", colorHex: "#2F80ED")
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("הוסף את האפליקציה שפתוחה עכשיו", systemImage: "tv")
                            Text(pkg).font(.caption).foregroundStyle(.secondary)
                                .environment(\.layoutDirection, .leftToRight)
                        }
                    }
                }
                Button(role: .destructive) {
                    store.shortcuts = Store.defaultShortcuts
                } label: {
                    Label("שחזור ברירת מחדל", systemImage: "arrow.counterclockwise")
                }
            } footer: {
                Text("טיפ: פתח בסטרימר את האפליקציה הרצויה, וכאן תופיע אפשרות להוסיף אותה בלחיצה.")
            }
        }
        .navigationTitle("גישה מהירה")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { EditButton() }
        }
        .sheet(item: $editing) { s in
            ShortcutForm(shortcut: s, isNew: isNew)
        }
        .preferredColorScheme(.dark)
    }
}

struct ShortcutForm: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @Environment(\.dismiss) private var dismiss

    @State var shortcut: AppShortcut
    let isNew: Bool
    @State private var color: Color = .blue

    private let symbols = ["play.rectangle.fill", "play.fill", "film.fill", "tv.fill", "popcorn.fill",
                           "sportscourt.fill", "music.note", "gamecontroller.fill", "globe", "star.fill",
                           "sparkles", "flame.fill", "heart.fill", "house.fill", "gearshape.fill", "folder.fill"]

    private let presets: [(String, String)] = [
        ("Nuvio", "nuvio://"),
        ("YouTube", "https://www.youtube.com"),
        ("Netflix", "https://www.netflix.com/title"),
        ("SmartTube", "com.teamsmart.videomanager.tv"),
        ("Disney+", "https://www.disneyplus.com"),
        ("Prime Video", "https://app.primevideo.com"),
        ("Spotify", "spotify://"),
        ("Kodi", "org.xbmc.kodi"),
        ("Stremio", "com.stremio.one"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        AppTile(shortcut: preview, size: 70)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField("שם", text: $shortcut.name)
                    TextField("com.nuvio.tv  או  nuvio://", text: $shortcut.link)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .environment(\.layoutDirection, .leftToRight)
                } header: {
                    Text("אפליקציה")
                } footer: {
                    Text("אפשר להכניס שם חבילה של כל אפליקציה שמותקנת בסטרימר (למשל com.nuvio.tv), או קישור ישיר (למשל nuvio://). קישור ישיר עובד הכי טוב, במיוחד לאפליקציות שלא הותקנו מחנות Google Play.")
                }

                Section("מוכנים מראש") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(presets, id: \.0) { p in
                                Button(p.0) {
                                    shortcut.name = p.0
                                    shortcut.link = p.1
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                Section("אייקון וצבע") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 12) {
                        ForEach(symbols, id: \.self) { sym in
                            Image(systemName: sym)
                                .font(.system(size: 17))
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(sym == shortcut.symbol ? color.opacity(0.9) : Color.white.opacity(0.08)))
                                .onTapGesture { shortcut.symbol = sym }
                        }
                    }
                    .padding(.vertical, 4)
                    ColorPicker("צבע", selection: $color, supportsOpacity: false)
                }

                Section {
                    Button {
                        remote.launch(preview.launchLink)
                    } label: {
                        Label("נסה עכשיו בטלוויזיה", systemImage: "play.tv")
                    }
                    .disabled(!remote.isConnected || shortcut.link.isEmpty)
                }
            }
            .navigationTitle(isNew ? "קיצור חדש" : "עריכת קיצור")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("ביטול") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("שמירה") { save() }
                        .disabled(shortcut.name.trimmingCharacters(in: .whitespaces).isEmpty ||
                                  shortcut.link.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { color = shortcut.color }
        }
        .preferredColorScheme(.dark)
    }

    private var preview: AppShortcut {
        var s = shortcut
        s.colorHex = color.hexString
        if s.name.isEmpty { s.name = "אפליקציה" }
        return s
    }

    private func save() {
        var s = shortcut
        s.colorHex = color.hexString
        s.link = s.link.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = store.shortcuts.firstIndex(where: { $0.id == s.id }) {
            store.shortcuts[i] = s
        } else {
            store.shortcuts.append(s)
        }
        dismiss()
    }
}
