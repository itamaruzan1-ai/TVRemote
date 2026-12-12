import SwiftUI

struct RemoteView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession

    @State private var showSettings = false
    @State private var showKeyboard = false
    @State private var showShortcuts = false
    @State private var pairTarget: TVDevice?

    var body: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, 20)
                .padding(.top, 6)

            Spacer(minLength: 10)

            navArea
                .padding(.horizontal, 20)

            Spacer(minLength: 14)

            mediaRow
                .environment(\.layoutDirection, .leftToRight)

            Spacer(minLength: 16)

            controls
                .environment(\.layoutDirection, .leftToRight)

            Spacer(minLength: 16)

            shortcutsRow

            Spacer(minLength: 6)
        }
        .background(Theme.bg.ignoresSafeArea())
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showKeyboard) {
            KeyboardSheet()
                .presentationDetents([.height(250)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showShortcuts) {
            NavigationStack { ShortcutsEditor() }
        }
        .sheet(item: $pairTarget) { dev in
            PairingView(device: dev)
        }
        .onAppear {
            if store.devices.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showSettings = true }
            }
        }
    }

    // MARK: top bar

    private var topBar: some View {
        HStack {
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Theme.button))
            }

            Spacer()

            deviceMenu

            Spacer()

            CircleKey(symbol: "power", size: 42, glyphSize: 17,
                      tint: remote.isConnected ? Color(red: 1, green: 0.33, blue: 0.33) : .white.opacity(0.4)) {
                remote.press(.power)
            }
        }
    }

    private var deviceMenu: some View {
        Menu {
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
            Button { showSettings = true } label: {
                Label("בחירת טלוויזיה…", systemImage: "tv.badge.wifi")
            }
        } label: {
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
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(statusText)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
        }
    }

    private var statusColor: Color {
        switch remote.status {
        case .connected: return .green
        case .connecting: return .yellow
        case .needsPairing: return .orange
        default: return .red
        }
    }

    private var statusText: String {
        switch remote.status {
        case .connected:
            if let app = remote.currentApp { return "מחובר · \(friendlyName(app))" }
            return "מחובר"
        case .connecting: return "מתחבר…"
        case .needsPairing: return "נדרש צימוד"
        case .noDevice: return "לא נבחרה טלוויזיה"
        case .offline: return "לא מחובר"
        }
    }

    private func friendlyName(_ pkg: String) -> String {
        if let s = store.shortcuts.first(where: { $0.link == pkg || $0.launchLink.hasSuffix(pkg) }) { return s.name }
        let known = ["com.nuvio.tv": "Nuvio", "com.nuvio.app": "Nuvio",
                     "com.google.android.youtube.tv": "YouTube", "com.netflix.ninja": "Netflix",
                     "com.google.android.tvlauncher": "מסך הבית", "com.google.android.apps.tv.launcherx": "מסך הבית",
                     "com.android.tv.settings": "הגדרות", "com.teamsmart.videomanager.tv": "SmartTube"]
        return known[pkg] ?? (pkg.split(separator: ".").last.map(String.init) ?? pkg)
    }

    // MARK: navigation

    @ViewBuilder
    private var navArea: some View {
        ZStack {
            Group {
                if store.style == .touchpad {
                    TouchPad(onMove: { remote.press($0) },
                             onSelect: { remote.press(.center) },
                             onLongStart: { remote.press(.center, .startLong) },
                             onLongEnd: { remote.press(.center, .endLong) })
                        .frame(maxHeight: 330)
                } else {
                    DPad(onMove: { remote.press($0) },
                         onSelect: { remote.press(.center) },
                         onLongStart: { remote.press(.center, .startLong) },
                         onLongEnd: { remote.press(.center, .endLong) })
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .opacity(remote.isConnected ? 1 : 0.35)
            .allowsHitTesting(remote.isConnected)

            if !remote.isConnected {
                statusOverlay
            }
        }
        .animation(.easeInOut(duration: 0.25), value: remote.isConnected)
    }

    @ViewBuilder
    private var statusOverlay: some View {
        VStack(spacing: 14) {
            switch remote.status {
            case .connecting:
                ProgressView().tint(.white).scaleEffect(1.3)
                Text("מתחבר ל\(store.defaultDevice?.name ?? "טלוויזיה")…")
                    .foregroundStyle(.white.opacity(0.8))
            case .needsPairing:
                Image(systemName: "link.badge.plus").font(.system(size: 34)).foregroundStyle(.orange)
                Text("צריך לצמד את הטלוויזיה פעם אחת").foregroundStyle(.white.opacity(0.85))
                Button("צימוד עכשיו") {
                    pairTarget = remote.device ?? store.defaultDevice
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            case .noDevice:
                Image(systemName: "tv").font(.system(size: 34)).foregroundStyle(.white.opacity(0.7))
                Text("עוד לא נבחרה טלוויזיה").foregroundStyle(.white.opacity(0.85))
                Button("בחירת טלוויזיה") { showSettings = true }
                    .buttonStyle(.borderedProminent)
            case .offline(let msg):
                Image(systemName: "wifi.exclamationmark").font(.system(size: 30)).foregroundStyle(.white.opacity(0.7))
                Text(msg.isEmpty ? "לא מחובר" : msg).foregroundStyle(.white.opacity(0.85))
                Text("מנסה שוב אוטומטית…").font(.footnote).foregroundStyle(.white.opacity(0.5))
                Button("נסה עכשיו") { remote.connect(to: store.defaultDevice) }
                    .buttonStyle(.bordered)
                    .tint(.white)
            case .connected:
                EmptyView()
            }
        }
        .multilineTextAlignment(.center)
        .padding()
    }

    // MARK: buttons

    private var mediaRow: some View {
        HStack(spacing: 14) {
            SmallKey(symbol: "backward.fill", repeats: true) { remote.press(.rewind) }
            SmallKey(symbol: "keyboard") { showKeyboard = true }
            SmallKey(symbol: "forward.fill", repeats: true) { remote.press(.fastForward) }
        }
        .allowsHitTesting(remote.isConnected)
        .opacity(remote.isConnected ? 1 : 0.45)
    }

    private var controls: some View {
        let s: CGFloat = 72, gap: CGFloat = 20
        return HStack(spacing: gap) {
            VStack(spacing: gap) {
                CircleKey(symbol: "chevron.left", size: s) { remote.press(.back) }
                CircleKey(symbol: "playpause.fill", size: s, glyphSize: 22) { remote.press(.playPause) }
            }
            VStack(spacing: gap) {
                CircleKey(symbol: "house.fill", size: s, glyphSize: 22) { remote.press(.home) }
                CircleKey(symbol: "speaker.slash.fill", size: s, glyphSize: 21) { remote.press(.mute) }
            }
            VolumePill(width: s, height: s * 2 + gap,
                       up: { remote.press(.volUp) },
                       down: { remote.press(.volDown) })
        }
        .allowsHitTesting(remote.isConnected)
        .opacity(remote.isConnected ? 1 : 0.45)
    }

    private var shortcutsRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("גישה מהירה")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                Spacer()
                Button { showShortcuts = true } label: {
                    Text("עריכה").font(.system(size: 13, weight: .semibold))
                }
            }
            .padding(.horizontal, 22)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(store.shortcuts) { s in
                        Button {
                            Haptics.click()
                            remote.launch(s.launchLink)
                        } label: {
                            AppTile(shortcut: s)
                        }
                        .buttonStyle(TileStyle())
                        .disabled(!remote.isConnected)
                    }
                    Button { showShortcuts = true } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                .frame(width: 58, height: 58)
                                .overlay(Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white.opacity(0.6)))
                            Text("הוספה").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 4)
            }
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
