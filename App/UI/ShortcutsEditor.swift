import SwiftUI
import PhotosUI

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
                            AppIconView(shortcut: s, height: 40)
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
                .onDelete { idx in
                    let gone = idx.map { store.shortcuts[$0] }
                    store.shortcuts.remove(atOffsets: idx)
                    for g in gone {
                        ImageStore.delete(g.imageFile)
                        store.layout.removeAll { $0.appID == g.id }
                    }
                }
            } header: {
                Text("קיצורי הדרך שלך")
            } footer: {
                Text("כל הקיצורים מופיעים במסך הראשי, בסדר הזה. אפשר לגרור לשינוי סדר ולהחליק למחיקה. אין הגבלה על מספר הקיצורים.")
            }

            Section {
                if !store.shortcuts.contains(where: { $0.effectivePackage == MediaLauncher.popcorn }) {
                    Button {
                        Haptics.click()
                        store.shortcuts.append(AppShortcut(name: "פופקורן", link: "popcorn://open", symbol: "popcorn.fill", colorHex: "#5B21D6", package: MediaLauncher.popcorn,
                                                           imageFile: IconService.own(MediaLauncher.popcorn).flatMap(ImageStore.save)))
                    } label: {
                        HStack(spacing: 14) {
                            Image("PopcornIcon").resizable().frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            Text("הוספת פופקורן")
                        }
                    }
                }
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
                        editing = AppShortcut(name: name, link: pkg, symbol: "play.rectangle.fill", colorHex: "#2F80ED", package: pkg)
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
    @State private var originalImage: String?
    @State private var photo: PhotosPickerItem?
    @State private var busy = false
    @State private var message: String?
    @State private var showSearch = false
    @State private var showURL = false
    @State private var urlText = ""
    @State private var saved = false
    @State private var showInstalled = false

    private let symbols = ["play.rectangle.fill", "play.fill", "film.fill", "tv.fill", "popcorn.fill",
                           "sportscourt.fill", "music.note", "gamecontroller.fill", "globe", "star.fill",
                           "sparkles", "flame.fill", "heart.fill", "house.fill", "gearshape.fill", "folder.fill"]

    private let presets: [(String, String, String?)] = [
        ("פופקורן", "popcorn://open", "com.ozan.popcorn"),
        ("Nuvio", "nuvio://", "com.nuvio.tv"),
        ("YouTube", "https://www.youtube.com", "com.google.android.youtube.tv"),
        ("Netflix", "https://www.netflix.com/title", "com.netflix.ninja"),
        ("SmartTube", "com.teamsmart.videomanager.tv", nil),
        ("Disney+", "https://www.disneyplus.com", "com.disney.disneyplus"),
        ("Prime Video", "https://app.primevideo.com", "com.amazon.amazonvideo.livingroom"),
        ("Spotify", "spotify://", "com.spotify.tv.android"),
        ("Kodi", "org.xbmc.kodi", nil),
        ("Stremio", "com.stremio.one", nil),
    ]

    private var packageBinding: Binding<String> {
        Binding(get: { shortcut.package ?? "" },
                set: { shortcut.package = $0.isEmpty ? nil : $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 14) {
                            AppTile(shortcut: preview, size: 76, shape: store.tileShape)
                            if store.tileShape == .banner {
                                AppTile(shortcut: preview, size: 54, showName: false, shape: .square)
                            }
                        }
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
                    Text("שם חבילה של כל אפליקציה שמותקנת בסטרימר (למשל com.nuvio.tv), או קישור ישיר (למשל nuvio://). קישור ישיר עובד הכי טוב לאפליקציות שלא הותקנו מ-Google Play.")
                }

                Section("מוכנים מראש") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(presets, id: \.0) { p in
                                Button(p.0) {
                                    shortcut.name = p.0
                                    shortcut.link = p.1
                                    shortcut.package = p.2
                                    if let i = IconService.own(p.2) { apply(i) }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                Section {
                    Button {
                        fetchFromPlay()
                    } label: {
                        Label("אייקון אמיתי מ-Google Play", systemImage: "wand.and.stars")
                    }
                    .disabled(busy)
                    Button { showSearch = true } label: {
                        Label("חיפוש אייקון ברשת", systemImage: "magnifyingglass")
                    }
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("העלאה מהתמונות", systemImage: "photo.on.rectangle")
                    }
                    Button { showURL = true } label: {
                        Label("קישור לתמונה", systemImage: "link")
                    }
                    if shortcut.imageFile != nil {
                        Button(role: .destructive) {
                            setImageFile(nil)
                        } label: {
                            Label("הסרת התמונה (חזרה לסמל וצבע)", systemImage: "trash")
                        }
                    }
                    if store.useADB {
                        Button { showInstalled = true } label: {
                            Label("בחירה מהאפליקציות שבסטרימר", systemImage: "list.bullet.rectangle")
                        }
                    }
                    TextField("שם חבילה, למשל com.nuvio.tv", text: packageBinding)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .environment(\.layoutDirection, .leftToRight)
                    if busy {
                        HStack { ProgressView(); Text("מחפש…").foregroundStyle(.secondary) }
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.orange)
                    }
                } header: {
                    Text("אייקון")
                } footer: {
                    Text("שם החבילה משמש למציאת האייקון האמיתי ולזיהוי האפליקציה שפתוחה בטלוויזיה. אם האפליקציה לא ב-Google Play – צלם את האייקון מהטלוויזיה והעלה מהתמונות.")
                }

                if shortcut.imageFile == nil {
                    Section("סמל וצבע") {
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
                }

                Section {
                    Button {
                        remote.open(preview)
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
            .onAppear {
                color = shortcut.color
                originalImage = shortcut.imageFile
            }
            .onDisappear {
                // Cancelled: throw away an image that was picked but not saved.
                if !saved, shortcut.imageFile != originalImage { ImageStore.delete(shortcut.imageFile) }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        apply(img)
                    }
                    photo = nil
                }
            }
            .sheet(isPresented: $showSearch) {
                IconSearchView(query: shortcut.name) { result, image in
                    apply(image)
                    if shortcut.package == nil { shortcut.package = result.package }
                    if shortcut.name.isEmpty { shortcut.name = result.name }
                    if shortcut.link.isEmpty { shortcut.link = result.package }
                }
            }
            .sheet(isPresented: $showInstalled) {
                InstalledAppsPicker { pkg in
                    shortcut.package = pkg
                    if shortcut.link.isEmpty || !shortcut.link.contains("://") { shortcut.link = pkg }
                    if shortcut.name.isEmpty {
                        shortcut.name = pkg.split(separator: ".").last.map { $0.capitalized } ?? pkg
                    }
                }
            }
            .alert("קישור לתמונה", isPresented: $showURL) {
                TextField("https://…", text: $urlText)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                Button("טעינה") { loadURL() }
                Button("ביטול", role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
    }

    private var preview: AppShortcut {
        var s = shortcut
        s.colorHex = color.hexString
        if s.name.isEmpty { s.name = "אפליקציה" }
        return s
    }

    private func setImageFile(_ name: String?) {
        if shortcut.imageFile != originalImage { ImageStore.delete(shortcut.imageFile) }
        shortcut.imageFile = name
    }

    private func apply(_ img: UIImage) {
        guard let file = ImageStore.save(img) else { return }
        setImageFile(file)
        message = nil
    }

    private func fetchFromPlay() {
        guard let pkg = shortcut.effectivePackage else {
            message = "הכנס שם חבילה (למשל com.nuvio.tv) בשדה למטה, או השתמש בחיפוש."
            return
        }
        if let i = IconService.own(pkg) { return apply(i) }
        busy = true
        message = nil
        Task {
            if let r = await IconService.lookup(package: pkg), let img = await IconService.download(r.imageURL) {
                apply(img)
                if shortcut.name.isEmpty { shortcut.name = r.name }
            } else {
                message = "לא נמצא ב-Google Play. נסה חיפוש לפי שם, או העלאה מהתמונות."
            }
            busy = false
        }
    }

    private func loadURL() {
        guard let u = URL(string: urlText.trimmingCharacters(in: .whitespaces)) else { return }
        busy = true
        Task {
            if let img = await IconService.download(u) { apply(img) } else { message = "לא הצלחתי לטעון את התמונה" }
            busy = false
            urlText = ""
        }
    }

    private func save() {
        var s = shortcut
        s.colorHex = color.hexString
        s.link = s.link.trimmingCharacters(in: .whitespacesAndNewlines)
        if let p = s.package?.trimmingCharacters(in: .whitespaces) { s.package = p.isEmpty ? nil : p }
        if s.imageFile != originalImage { ImageStore.delete(originalImage) }
        if let i = store.shortcuts.firstIndex(where: { $0.id == s.id }) {
            store.shortcuts[i] = s
        } else {
            store.shortcuts.append(s)
        }
        saved = true
        dismiss()
    }
}

/// Searches Google Play by app name and lets you pick the icon.
struct IconSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @State var query: String
    let onPick: (IconResult, UIImage) -> Void

    @State private var results: [IconResult] = []
    @State private var loading = false
    @State private var picking: String?
    @State private var searched = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    TextField("שם האפליקציה", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.search)
                        .onSubmit(run)
                    Button("חיפוש", action: run).buttonStyle(.borderedProminent)
                }
                .padding(.horizontal)

                if loading {
                    ProgressView().padding(.top, 40)
                } else if searched && results.isEmpty {
                    Text("לא נמצאו תוצאות").foregroundStyle(.secondary).padding(.top, 40)
                }

                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14)], spacing: 16) {
                        ForEach(results) { r in
                            Button { pick(r) } label: {
                                VStack(spacing: 6) {
                                    AsyncImage(url: r.imageURL) { img in
                                        img.resizable().aspectRatio(contentMode: .fill)
                                    } placeholder: {
                                        Color.white.opacity(0.08)
                                    }
                                    .frame(width: 72, height: 72)
                                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                                    .overlay {
                                        if picking == r.package { ProgressView() }
                                    }
                                    Text(r.name).font(.caption).foregroundStyle(.white).lineLimit(2)
                                        .multilineTextAlignment(.center)
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            .padding(.top)
            .navigationTitle("חיפוש אייקון")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("סגירה") { dismiss() } }
            }
            .onAppear { if !query.isEmpty { run() } }
        }
        .preferredColorScheme(.dark)
    }

    private func run() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        loading = true
        Task {
            results = await IconService.search(q)
            loading = false
            searched = true
        }
    }

    private func pick(_ r: IconResult) {
        picking = r.package
        Task {
            if let img = await IconService.download(r.imageURL) {
                onPick(r, img)
                dismiss()
            }
            picking = nil
        }
    }
}
