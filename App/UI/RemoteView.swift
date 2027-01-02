import SwiftUI

struct RemoteView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @Environment(\.scenePhase) private var phase

    @ObservedObject private var book = AddressBook.shared
    @State private var showSettings = false
    @State private var showPower = false
    @State private var wakeFailed = false
    @State private var showKeyboard = false
    @State private var showShortcuts = false
    @State private var showGallery = false
    @State private var showMovieSearch = false
    @State private var showWatchToday = false
    @State private var fromWidget: MediaMatch?
    @State private var order: TitleSheet.Order?         // Popcorn asked to start it at once
    @State private var editing = false
    @State private var pairTarget: TVDevice?
    @ObservedObject private var nowPlaying = NowPlaying.shared
    @ObservedObject private var launcher = AppLauncher.shared
    @ObservedObject private var maintenance = Maintenance.shared
    @State private var askStopRecording = false

    private var recordingBusy: Bool { maintenance.recording || maintenance.fetchingVideo }
    /// A poster or the search key of the home screen widget.
    private func opened(_ url: URL) {
        let asked = WidgetFeed.ordered(from: url)
        let title = asked?.match ?? WidgetFeed.shared.title(from: url)
        order = asked.map { .init(episode: $0.episode, at: $0.at) }
        guard title != nil || url.host() == "search" else { return }
        let wait = covered ? 0.6 : 0.3          // another page may be open; it has to leave first
        showSettings = false
        showKeyboard = false
        showShortcuts = false
        showGallery = false
        showWatchToday = false
        fromWidget = nil
        if title != nil { showMovieSearch = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            if let title { fromWidget = title } else { showMovieSearch = true }
        }
    }

    /// Whatever is open over the remote goes. Without a TV the page where one is chosen comes.
    private func bare() {
        showKeyboard = false
        showShortcuts = false
        showGallery = false
        showMovieSearch = false
        showWatchToday = false
        showPower = false
        fromWidget = nil
        pairTarget = nil
        launcher.pending = nil
        editing = false
        showSettings = store.devices.isEmpty
    }

    private func feedWidgets() async {
        guard phase == .active else { return }
        async let eyes: Void = watchPlace()
        await feed()
        await eyes
    }
    /// While the remote is looked at it knows where the TV is.
    private func watchPlace() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if !Task.isCancelled { await remote.look() }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
        }
    }
    private func feed() async {
        try? await Task.sleep(nanoseconds: 6_000_000_000)       // the remote comes first
        if !Task.isCancelled { await WidgetFeed.shared.refreshPicks() }
    }

    private var covered: Bool { showSettings || showKeyboard || showShortcuts || showGallery || showMovieSearch || showWatchToday || fromWidget != nil }

    private var pollNowPlaying: Bool {
        store.nowPlaying && remote.looksConnected && (phase == .active || store.nowPlayingCenter) &&
            (!store.traktAccess.isEmpty || store.useADB)
    }

    @ObservedObject private var sleep = SleepTimer.shared

    private var catchVolume: Bool {
        store.hardwareVolume && remote.looksConnected && phase == .active
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if store.appleStyle {
                    appleTopBar
                } else if editing {
                    editBar
                } else {
                    topBar
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)

            if store.appleStyle {
                statusLine.padding(.top, 8)
            }

            if store.nowPlaying, remote.looksConnected, !editing, let item = nowPlaying.item {
                NowPlayingBar(item: item)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            ZStack {
                if store.appleStyle {
                    AppleRemoteView(openShortcuts: { showShortcuts = true })
                        .padding(.top, 14)
                        .padding(.bottom, 8)
                } else {
                    GridRemoteView(editing: $editing,
                                   openKeyboard: { showKeyboard = true },
                                   openShortcuts: { showShortcuts = true })
                        .padding(.horizontal, 14)
                        .padding(.top, 14)
                        .padding(.bottom, 6)
                }

                if !remote.looksConnected && !editing {
                    statusCard
                }
            }
        }
        .overlay(alignment: .bottom) {
            if store.appleStyle && !editing {
                HStack {
                    watchTodayButton
                    Spacer()
                    popcornButton
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 2)
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .background(
            ZStack {
                Theme.bg
                VolumeCatcher().frame(width: 1, height: 1)
            }
            .ignoresSafeArea()
        )
        .actionCard(isPresented: $showPower) {
            PowerCard(name: store.defaultDevice?.name ?? "הסטרימר", canReboot: store.useADB,
                      off: { showPower = false; remote.press(.power) },
                      reboot: { showPower = false; Task { await Maintenance.shared.reboot() } },
                      cancel: { showPower = false })
        }
        .modifier(RecordingResult(asking: $askStopRecording, covered: covered))
        .actionCard(isPresented: $wakeFailed) {
            VStack(spacing: 18) {
                Image(systemName: "powersleep").font(.system(size: 36, weight: .semibold)).foregroundStyle(.white).riseIn(0)
                CardTitle(title: "הסטרימר ישן",
                          message: "הוא מתנתק מהרשת כמה שניות אחרי כיבוי, ואז אפשר להדליק אותו רק מהשלט הרגיל.").riseIn(1)
                CardButton(title: "הבנתי", primary: true) { wakeFailed = false }.riseIn(2)
            }
        }
        .actionCard(isPresented: Binding(get: { launcher.pending != nil }, set: { if !$0 { launcher.pending = nil } })) {
            if let app = launcher.pending {
                ConfirmCard(title: "לעבור ל-\(app.name)?",
                            message: nowPlaying.item.map { "\($0.title) ייעצר" },
                            confirm: "מעבר",
                            onConfirm: { launcher.pending = nil; remote.open(app) },
                            onCancel: { launcher.pending = nil }) {
                    SwitchIcons(from: remote.currentApp.flatMap { store.shortcut(forPackage: $0) }, package: remote.currentApp, to: app)
                }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .alert("הטלוויזיה קיבלה כתובת חדשה", isPresented: Binding(get: { book.offer != nil && !covered }, set: { _ in }), presenting: book.offer) { m in
            Button("התחברות") { book.go(m) }
            Button("לא עכשיו", role: .cancel) { book.refuse() }
        } message: { m in
            Text("„\(m.to.name)” נמצאת עכשיו בכתובת \u{2068}\(m.to.host)\u{2069}. להתחבר אליה?")
        }
        .sheet(isPresented: $showKeyboard) {
            KeyboardSheet()
                .presentationDetents([.height(170)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showShortcuts) { NavigationStack { ShortcutsEditor() } }
        .sheet(isPresented: $showGallery) { WidgetGallery() }
        .onReceive(NotificationCenter.default.publisher(for: .powerTapped)) { _ in powerTapped() }
        .onChange(of: nowPlaying.playback) { _, _ in NowPlayingCenter.shared.update(nowPlaying.item) }
        .sheet(isPresented: $showMovieSearch) { MovieSearchView() }
        .sheet(isPresented: $showWatchToday) { WatchTodayView() }
        .sheet(item: $fromWidget) { TitleSheet(match: $0, order: order) }
        .onOpenURL { opened($0) }
        .onReceive(NotificationCenter.default.publisher(for: .showRemote)) { _ in bare() }
        .task(id: phase) { await feedWidgets() }
        .sheet(item: $pairTarget) { dev in PairingView(device: dev) }
        .onAppear {
            let r = remote
            HardwareVolume.shared.onUp = { [weak r] in r?.press(.volUp) }
            HardwareVolume.shared.onDown = { [weak r] in r?.press(.volDown) }
            if catchVolume { HardwareVolume.shared.start() }
            AutoIcons.fill(store)
            AudioKeeper.shared.apply()
            NowPlayingCenter.shared.update(nowPlaying.item)
            if UserDefaults.standard.bool(forKey: "openMovieSearch") {
                UserDefaults.standard.set(false, forKey: "openMovieSearch")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showMovieSearch = true }
            }
            if store.devices.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showSettings = true }
            }
        }
        .onChange(of: pollNowPlaying, initial: true) { _, on in
            if on { nowPlaying.start(remote: remote) } else { nowPlaying.stop() }
        }
        .animation(.easeInOut(duration: 0.3), value: nowPlaying.item)
        .onChange(of: remote.isConnected) { _, on in
            if on { Maintenance.shared.autoCleanIfDue(); Maintenance.shared.undoStandbyExperiment() }
        }
        .onChange(of: remote.keyboardRequest) { _, _ in
            if phase == .active {
                if store.autoKeyboard && !showKeyboard { showKeyboard = true }
            } else if store.keyboardNotify {
                BackgroundKeyboard.shared.notifyKeyboard(app: remote.currentApp.map { friendlyName($0) })
            }
        }
        .onChange(of: nowPlaying.item) { _, item in NowPlayingCenter.shared.update(item) }
        .onChange(of: phase) { _, p in if p == .active { NowPlayingCenter.shared.update(nowPlaying.item) } }
        .onChange(of: store.islandEndTime) { _, _ in NowPlayingCenter.shared.update(nowPlaying.item) }
        .onChange(of: store.nowPlayingCenter) { _, _ in
            AudioKeeper.shared.apply()
            NowPlayingCenter.shared.update(nowPlaying.item)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openMovieSearch)) { _ in
            UserDefaults.standard.set(false, forKey: "openMovieSearch")
            showSettings = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { showMovieSearch = true }
        }
        .onChange(of: catchVolume) { _, on in
            if on { HardwareVolume.shared.start() } else { HardwareVolume.shared.stop() }
        }
        .onChange(of: store.shortcuts) { _, _ in AutoIcons.fill(store) }
        .onChange(of: store.appleStyle) { _, _ in editing = false }
        .onReceive(NotificationCenter.default.publisher(for: .startLayoutEditing)) { _ in
            showSettings = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                withAnimation(.easeInOut(duration: 0.2)) { editing = true }
            }
        }
    }

    // MARK: power

    /// On: ask what to do. Asleep or unreachable: turn it on.
    private func powerTapped() {
        Task {
            if remote.isOn, await remote.isReachable() {
                showPower = true
            } else if !(await remote.wake()) {
                wakeFailed = true
            }
        }
    }

    // MARK: top bars

    private var topBar: some View {
        HStack {
            circleButton("gearshape.fill") { showSettings = true }
            Spacer()
            if recordingBusy { RecordingPill(height: 42) { askStopRecording = true } } else { deviceMenu }
            Spacer()
            CircleKey(symbol: "power", size: 42, glyphSize: 17,
                      tint: remote.looksConnected ? Color(red: 1, green: 0.33, blue: 0.33) : .white.opacity(0.4)) {
                powerTapped()
            }
        }
    }

    private var editBar: some View {
        HStack {
            circleButton("plus") { showGallery = true }
            Spacer()
            VStack(spacing: 1) {
                Text("עריכת מסך").font(.system(size: 16, weight: .semibold))
                Text("גרור להזזה · ⤡ לשינוי גודל").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { editing = false }
                Haptics.tap()
            } label: {
                Text("סיום")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Capsule().fill(Color.white))
            }
        }
        .frame(height: 42)
    }

    private var appleTopBar: some View {
        HStack(spacing: 12) {
            CircleKey(symbol: "speaker.slash.fill", size: 52, glyphSize: 18) { remote.press(.mute) }
            Spacer(minLength: 0)
            if recordingBusy {
                RecordingPill(height: 52) { askStopRecording = true }
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else {
            Menu { menuItems } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                    Image(systemName: "tv")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 22, height: 18)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white))
                    Text(store.defaultDevice?.name ?? "אין טלוויזיה")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .glassKey(Capsule())
            }
            .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
            Spacer(minLength: 0)
            CircleKey(symbol: "power", size: 52, glyphSize: 19) { powerTapped() }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: recordingBusy)
        .environment(\.layoutDirection, .leftToRight)
    }

    private var watchTodayButton: some View {
        Button { showWatchToday = true } label: {
            Image(systemName: "sparkles.tv.fill")
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 62, height: 62)
                .glassKey(Circle())
        }
        .accessibilityLabel("מה רואים היום?")
    }

    private var popcornButton: some View {
        Button { showMovieSearch = true } label: {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: "popcorn.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.black)
                        .padding(3)
                        .background(Circle().fill(Color.white))
                        .offset(x: 8, y: 4)
                }
                .frame(width: 62, height: 62)
                .glassKey(Circle())
            }
    }

    private func circleButton(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 42, height: 42)
                .glassKey(Circle())
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        ForEach(store.devices) { dev in
            Button {
                if dev.paired {
                    store.makeDefault(dev)
                    remote.connect(to: store.defaultDevice)
                } else {
                    pairTarget = dev
                }
            } label: {
                if dev.host == store.defaultHost {
                    Label(dev.name, systemImage: "checkmark")
                } else {
                    Text(dev.name)
                }
            }
        }
        Divider()
        Button { showMovieSearch = true } label: { Label("חיפוש סרט", systemImage: "magnifyingglass") }
        Button { showWatchToday = true } label: { Label("מה רואים היום?", systemImage: "sparkles.tv") }
        Button { showSettings = true } label: { Label("הגדרות", systemImage: "gearshape") }
        if !store.appleStyle {
            Button {
                withAnimation { editing = true }
            } label: { Label("עריכת מסך", systemImage: "square.and.pencil") }
        }
    }

    private var deviceMenu: some View {
        Menu { menuItems } label: {
            VStack(spacing: 2) {
                HStack(spacing: 5) {
                    Text(store.defaultDevice?.name ?? "אין טלוויזיה")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                statusLine
            }
            .padding(.horizontal, 10)
        }
    }

    // MARK: status

    private var statusLine: some View {
        HStack(spacing: 6) {
            Circle().fill(statusColor).frame(width: 7, height: 7)
            if remote.looksConnected, let pkg = remote.currentApp {
                CurrentAppIcon(package: pkg)
            }
            Text(statusText)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            if let time = sleep.label {
                Button { showPower = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "moon.fill")
                        Text(time).monospacedDigit()
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(red: 0.72, green: 0.7, blue: 1))
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("טיימר שינה")
                .transition(.opacity)
            }
        }
    }

    private var statusColor: Color {
        if remote.isRenewing { return .green }
        switch remote.status {
        case .connected: return .green
        case .connecting: return .yellow
        case .needsPairing: return .orange
        default: return .red
        }
    }

    private var statusText: String {
        if remote.isWaking { return "מדליק…" }
        if remote.looksConnected { return remote.currentApp.map { "מחובר · \(friendlyName($0))" } ?? "מחובר" }
        switch remote.status {
        case .connected: return "מחובר"
        case .connecting: return "מתחבר…"
        case .needsPairing: return "נדרש צימוד"
        case .noDevice: return "לא נבחרה טלוויזיה"
        case .offline: return "לא מחובר"
        }
    }

    private func friendlyName(_ pkg: String) -> String {
        if AppLauncher.isHome(pkg) { return "בית" }
        if let s = store.shortcut(forPackage: pkg) { return s.name }
        let known = [MediaLauncher.popcorn: "פופקורן", "com.ozan.lyricstv": "מתנגן", "com.nuvio.tv": "Nuvio", "com.nuvio.app": "Nuvio",
                     "com.google.android.youtube.tv": "YouTube", "com.netflix.ninja": "Netflix",
                     "com.google.android.tvlauncher": "מסך הבית", "com.google.android.apps.tv.launcherx": "מסך הבית",
                     "com.android.tv.settings": "הגדרות", "com.teamsmart.videomanager.tv": "SmartTube"]
        return known[pkg] ?? (pkg.split(separator: ".").last.map(String.init) ?? pkg)
    }

    @ViewBuilder
    private var statusCard: some View {
        VStack(spacing: 14) {
            switch remote.status {
            case .connecting:
                ProgressView().tint(.white).scaleEffect(1.3)
                Text("מתחבר ל\(store.defaultDevice?.name ?? "טלוויזיה")…")
                    .foregroundStyle(.white.opacity(0.85))
            case .needsPairing:
                Image(systemName: "link.badge.plus").font(.system(size: 34)).foregroundStyle(.orange)
                Text("צריך לצמד את הטלוויזיה פעם אחת").foregroundStyle(.white.opacity(0.9))
                Button("צימוד עכשיו") { pairTarget = remote.device ?? store.defaultDevice }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
            case .noDevice:
                Image(systemName: "tv").font(.system(size: 34)).foregroundStyle(.white.opacity(0.7))
                Text("עוד לא נבחרה טלוויזיה").foregroundStyle(.white.opacity(0.9))
                Button("בחירת טלוויזיה") { showSettings = true }
                    .buttonStyle(.borderedProminent)
            case .offline(let msg):
                Image(systemName: "wifi.exclamationmark").font(.system(size: 30)).foregroundStyle(.white.opacity(0.7))
                Text(remote.isWaking ? "מדליק את הסטרימר…" : (msg.isEmpty ? "לא מחובר" : msg)).foregroundStyle(.white.opacity(0.9))
                Text("מנסה שוב אוטומטית…").font(.footnote).foregroundStyle(.white.opacity(0.5))
                Button("נסה עכשיו") { remote.connect(to: store.defaultDevice) }
                    .buttonStyle(.bordered)
                    .tint(.white)
            case .connected:
                EmptyView()
            }
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.ultraThinMaterial))
        .padding(.horizontal, 40)
    }
}

/// Small icon of the app that is open on the TV.
struct CurrentAppIcon: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var icons = PackageIcons.shared
    let package: String

    var body: some View {
        if AppLauncher.isHome(package) {
            Image(systemName: "house.fill").font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
        } else if let s = store.shortcut(forPackage: package), s.imageFile != nil {
            AppIconView(shortcut: s, height: 16)
        } else if let img = icons.image(for: package) {
            Image(uiImage: img)
                .resizable()
                .frame(width: 16, height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else if let s = store.shortcut(forPackage: package) {
            AppIconView(shortcut: s, height: 16)
        }
    }
}

struct TileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension Notification.Name {
    static let startLayoutEditing = Notification.Name("startLayoutEditing")
    static let powerTapped = Notification.Name("powerTapped")
}
