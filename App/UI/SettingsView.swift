import SwiftUI

/// Main settings page: the TV on top, then one short row per subject.
struct SettingsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { TVSettings(close: { dismiss() }) } label: { tvCard }
                }

                Section("השלט") {
                    link("מראה", "paintbrush.fill", .blue) { AppearanceSettings() }
                    link("כפתורים ומגע", "hand.tap.fill", .indigo) { ControlSettings() }
                    link("גישה מהירה", "square.grid.2x2.fill", .orange) { QuickAccessSettings() }
                    link("מקלדת", "keyboard.fill", .gray) { KeyboardSettings() }
                }

                Section("סרטים וסדרות") {
                    link("מתנגן עכשיו", "play.rectangle.fill", .pink) { NowPlayingSettings() }
                    link("ווידג׳ט הערב", "square.stack.fill", .cyan) { TonightSettings() }
                    link("דירוגי הסטרימינג", "list.number", .red) { ChartSettings() }
                    link("Siri", "mic.fill", .purple) { SiriSettings() }
                }

                Section {
                    link("פתיחת אפליקציה", "arrow.up.forward.app.fill", .purple) { OpenAppPage() }
                    link("ניקוי ותחזוקה", "sparkles", .teal) { MaintenanceView() }
                    link("אפליקציות ואחסון", "internaldrive.fill", .green) { AppsManagerView() }
                    link("חיבור ADB", "cable.connector", .brown) { ADBSettings() }
                } header: {
                    Text("הסטרימר")
                } footer: {
                    Text("גרסה \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 14)
                }
            }
            .navigationTitle("הגדרות")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("סיום") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var tvCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "tv.fill")
                .font(.system(size: 22))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(white: 0.28)))
            VStack(alignment: .leading, spacing: 4) {
                Text(store.defaultDevice?.name ?? "בחירת טלוויזיה")
                    .font(.title3.weight(.semibold))
                if store.defaultDevice != nil {
                    HStack(spacing: 6) {
                        Circle().fill(remote.looksConnected ? Color.green : .red).frame(width: 8, height: 8)
                        Text(remote.looksConnected ? "מחובר" : "לא מחובר")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func link<Page: View>(_ title: String, _ symbol: String, _ color: Color,
                                  @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink(destination: page) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color))
                Text(title)
            }
        }
    }
}

/// Which TV the remote controls, and adding new ones.
struct TVSettings: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @StateObject private var discovery = Discovery()
    @ObservedObject private var book = AddressBook.shared
    var close: () -> Void

    @State private var pairTarget: TVDevice?
    @State private var showManual = false
    @State private var manualIP = ""

    private var newFound: [TVDevice] {
        discovery.found.filter { f in !store.devices.contains { $0.host == f.host } }
    }

    var body: some View {
        List {
            if let m = book.offer {
                Section {
                    Button { book.go(m); close() } label: {
                        Label("התחברות ל„\(m.to.name)” בכתובת החדשה", systemImage: "arrow.triangle.2.circlepath")
                    }
                } footer: {
                    Text("הכתובת השתנתה: ") + Text("\u{2068}\(m.from.host)\u{2069} ← \u{2068}\(m.to.host)\u{2069}. אין צורך בצימוד מחדש.")
                }
            }

            if !store.devices.isEmpty {
                Section {
                    ForEach(store.devices) { dev in
                        Button { choose(dev) } label: {
                            deviceRow(dev, isDefault: dev.host == store.defaultHost)
                        }
                        .swipeActions {
                            Button(role: .destructive) { store.remove(dev.host) } label: {
                                Label("מחיקה", systemImage: "trash")
                            }
                            Button { pairTarget = dev } label: {
                                Label("צימוד מחדש", systemImage: "link")
                            }
                            .tint(.orange)
                        }
                    }
                } header: {
                    Text("הטלוויזיות שלי")
                } footer: {
                    Text("השלט מתחבר לבד לטלוויזיה המסומנת. החלקה על שורה: מחיקה או צימוד מחדש.")
                }
            }

            Section {
                ForEach(newFound) { dev in
                    Button { choose(dev) } label: { deviceRow(dev, isDefault: false) }
                }
                if discovery.searching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("מחפש…").foregroundStyle(.secondary)
                    }
                } else {
                    Button { discovery.start() } label: {
                        Label("חיפוש מחדש", systemImage: "arrow.clockwise")
                    }
                }
                Button { showManual = true } label: {
                    Label("הוספה לפי כתובת IP", systemImage: "number")
                }
            } header: {
                Text("הוספת טלוויזיה")
            } footer: {
                Text("הטלפון והסטרימר צריכים להיות על אותה רשת Wi‑Fi.")
            }
        }
        .navigationTitle("טלוויזיות")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $pairTarget) { dev in
            PairingView(device: dev) { close() }
        }
        .alert("הוספה לפי כתובת IP", isPresented: $showManual) {
            TextField("192.168.1.20", text: $manualIP)
                .keyboardType(.decimalPad)
            Button("הוספה") {
                let ip = manualIP.trimmingCharacters(in: .whitespaces)
                guard !ip.isEmpty else { return }
                choose(TVDevice(name: "Mi Box (\(ip))", host: ip))
                manualIP = ""
            }
            Button("ביטול", role: .cancel) {}
        } message: {
            Text("את הכתובת אפשר למצוא בסטרימר: הגדרות ← רשת ואינטרנט.")
        }
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop() }
    }

    private func deviceRow(_ dev: TVDevice, isDefault: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "tv")
                .font(.system(size: 20))
                .foregroundStyle(isDefault ? Color.accentColor : .secondary)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(dev.name).foregroundStyle(.primary)
                Text(dev.paired ? dev.host : "\(dev.host) · לא מצומד")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .environment(\.layoutDirection, .leftToRight)
            }
            Spacer()
            if isDefault {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
            }
        }
    }

    private func choose(_ dev: TVDevice) {
        let saved = store.devices.first { $0.host == dev.host } ?? dev
        if saved.paired {
            store.makeDefault(saved)
            remote.connect(to: store.defaultDevice)
            close()
        } else {
            pairTarget = saved
        }
    }
}

struct AppearanceSettings: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Form {
            Section {
                Toggle("עיצוב כמו השלט של אפל", isOn: $store.appleStyle.animation())
                if store.appleStyle {
                    Picker("פס הווליום", selection: $store.appleVolume) {
                        ForEach(AppleVolume.allCases) { Text($0.title).tag($0) }
                    }
                } else {
                    Button("עריכת מסך השלט") {
                        NotificationCenter.default.post(name: .startLayoutEditing, object: nil)
                    }
                }
            } footer: {
                if !store.appleStyle {
                    Text("גרור ווידג׳טים, משוך את ⤡ לשינוי גודל, + להוספה.")
                }
            }
            if #available(iOS 26.0, *) {
                Section {
                    Toggle("זכוכית (Liquid Glass)", isOn: $store.liquidGlass)
                } footer: {
                    Text("אם השלט מרגיש לך איטי – כבה.")
                }
            }
            Section("גודל הכפתורים · \(Int((store.buttonScale * 100).rounded()))%") {
                Slider(value: $store.buttonScale, in: 0.8...1.3, step: 0.05)
            }
        }
        .navigationTitle("מראה")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ControlSettings: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Form {
            Section {
                Toggle("רטט בלחיצה", isOn: $store.haptics)
                Toggle("ווליום מכפתורי הטלפון", isOn: $store.hardwareVolume)
            }
            Section {
                Slider(value: $store.swipeSensitivity, in: 0...1)
            } header: {
                Text("רגישות החלקה · \(sensitivityText)")
            } footer: {
                Text("רגישות גבוהה: מספיקה החלקה קצרה כדי לזוז צעד.")
            }
            Section {
                Slider(value: $store.repeatInterval, in: 0.15...0.8, step: 0.05)
            } header: {
                Text("חזרה בהחזקה · כל \(String(format: "%.2f", store.repeatInterval)) שנ׳")
            } footer: {
                Text("כל כמה זמן זזים עוד צעד כשהאצבע נשארת על המשטח.")
            }
        }
        .navigationTitle("כפתורים ומגע")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var sensitivityText: String {
        switch store.swipeSensitivity {
        case ..<0.3: return "נמוכה"
        case ..<0.7: return "בינונית"
        default: return "גבוהה"
        }
    }
}

struct QuickAccessSettings: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Form {
            Section {
                NavigationLink("עריכת האפליקציות") { ShortcutsEditor() }
            }
            if store.appleStyle {
                Section {
                    Toggle("הצגה במסך השלט", isOn: $store.appleShortcuts)
                }
            }
            Section("תצוגה") {
                Toggle("כותרת \"גישה מהירה\"", isOn: $store.showShortcutsTitle)
                Toggle("שמות מתחת לאייקונים", isOn: $store.showAppNames)
                Toggle("מרכוז", isOn: $store.centerShortcuts)
                Picker("צורת האייקון", selection: $store.tileShape) {
                    ForEach(TileShape.allCases) { Text($0.title).tag($0) }
                }
            }
        }
        .navigationTitle("גישה מהירה")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct KeyboardSettings: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Form {
            Section {
                Toggle("פתיחה אוטומטית", isOn: $store.autoKeyboard)
            } footer: {
                Text("המקלדת נפתחת בטלפון כשהיא נפתחת בטלוויזיה.")
            }
            Section {
                Toggle("התראה להקלדה ברקע", isOn: Binding(
                    get: { store.keyboardNotify },
                    set: { on in
                        if on {
                            BackgroundKeyboard.shared.requestPermission { ok in
                                store.keyboardNotify = ok
                                BackgroundKeyboard.shared.setKeepAlive(ok)
                            }
                        } else {
                            store.keyboardNotify = false
                            BackgroundKeyboard.shared.setKeepAlive(false)
                        }
                    }))
            } footer: {
                Text("התראה שאפשר להקליד בתוכה גם כשהשלט סגור. השלט נשאר מחובר ברקע וצורך קצת יותר סוללה.")
            }
        }
        .navigationTitle("מקלדת")
        .navigationBarTitleDisplayMode(.inline)
    }
}
