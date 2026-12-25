import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @Environment(\.dismiss) private var dismiss
    @StateObject private var discovery = Discovery()

    @State private var pairTarget: TVDevice?
    @State private var showManual = false
    @State private var manualIP = ""

    private var newFound: [TVDevice] {
        discovery.found.filter { f in !store.devices.contains { $0.host == f.host } }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if store.devices.isEmpty {
                        Text("עוד לא נשמרה טלוויזיה. בחר אחת מהרשימה למטה.")
                            .foregroundStyle(.secondary)
                    }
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
                    Text("הטלוויזיה שלי")
                } footer: {
                    Text("הטלוויזיה המסומנת היא ברירת המחדל – בכל פתיחה של האפליקציה השלט יתחבר אליה אוטומטית.")
                }

                Section {
                    ForEach(newFound) { dev in
                        Button { choose(dev) } label: { deviceRow(dev, isDefault: false) }
                    }
                    if discovery.searching {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("מחפש טלוויזיות ברשת…").foregroundStyle(.secondary)
                        }
                    } else if newFound.isEmpty {
                        Text("לא נמצאו טלוויזיות חדשות").foregroundStyle(.secondary)
                    }
                    Button { discovery.start() } label: {
                        Label("חיפוש מחדש", systemImage: "arrow.clockwise")
                    }
                    Button { showManual = true } label: {
                        Label("הוספה לפי כתובת IP", systemImage: "number")
                    }
                } header: {
                    Text("טלוויזיות ברשת")
                } footer: {
                    Text("הטלפון והסטרימר צריכים להיות על אותה רשת Wi‑Fi.")
                }

                Section {
                    Toggle(isOn: $store.appleStyle.animation()) {
                        Label("עיצוב כמו השלט של אפל", systemImage: "apple.logo")
                    }
                    if !store.appleStyle {
                        Button {
                            NotificationCenter.default.post(name: .startLayoutEditing, object: nil)
                        } label: {
                            Label("עריכת מסך השלט", systemImage: "square.and.pencil")
                        }
                        Picker("צורת אייקון", selection: $store.tileShape) {
                            ForEach(TileShape.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("גודל הכפתורים: \(Int(store.buttonScale * 100))%")
                        Slider(value: $store.buttonScale, in: 0.8...1.3, step: 0.05)
                    }
                } header: {
                    Text("מראה השלט")
                } footer: {
                    Text(store.appleStyle
                         ? "מסך זהה לשלט של אפל. כבה את העיצוב כדי לחזור למסך שאפשר לערוך."
                         : "בעריכת מסך: גרור ווידג׳טים, משוך את ⤡ לשינוי גודל, + להוספה.")
                }

                Section {
                    NavigationLink {
                        ShortcutsEditor()
                    } label: {
                        Label("קיצורי דרך לאפליקציות", systemImage: "square.grid.2x2.fill")
                    }
                    Toggle("כותרת \"גישה מהירה\"", isOn: $store.showShortcutsTitle)
                    Toggle("שמות מתחת לאייקונים", isOn: $store.showAppNames)
                    Toggle("מרכוז האפליקציות", isOn: $store.centerShortcuts)
                    if store.appleStyle {
                        Toggle("הצג גישה מהירה בעיצוב אפל", isOn: $store.appleShortcuts)
                    }
                } header: {
                    Text("גישה מהירה לאפליקציות")
                }

                Section {
                    Toggle("כפתורי הווליום של הטלפון", isOn: $store.hardwareVolume)
                    if store.appleStyle {
                        Picker("מיקום הווליום", selection: $store.appleVolume) {
                            ForEach(AppleVolume.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    Toggle("רטט בלחיצה", isOn: $store.haptics)
                    Toggle("לפתוח מקלדת כשהיא נפתחת בטלוויזיה", isOn: $store.autoKeyboard)
                    VStack(alignment: .leading) {
                        Text("רגישות החלקה: \(sensitivityText)")
                        Slider(value: $store.swipeSensitivity, in: 0...1)
                    }
                    VStack(alignment: .leading) {
                        Text("מהירות חזרה בהחזקה: \(String(format: "%.1f", store.repeatInterval)) שנ׳ לצעד")
                        Slider(value: $store.repeatInterval, in: 0.15...0.8, step: 0.05)
                    }
                } header: {
                    Text("שליטה ותגובה")
                } footer: {
                    Text("רגישות גבוהה = צריך להחליק פחות כדי לזוז צעד. מהירות חזרה = כל כמה זמן זז עוד צעד כשמחזיקים את האצבע.")
                }

                Section {
                    Toggle("כרטיס \"מתנגן עכשיו\" במרכז הבקרה", isOn: $store.nowPlayingCenter)
                    NavigationLink {
                        NowPlayingSettings()
                    } label: {
                        Label("מתנגן עכשיו (Nuvio · Trakt · TMDB)", systemImage: "film.stack")
                    }
                    NavigationLink {
                        SiriSettings()
                    } label: {
                        Label("Siri – הפעלת סרטים בקול", systemImage: "mic.fill")
                    }
                } header: {
                    Text("מדיה וסירי")
                } footer: {
                    Text(store.nowPlayingCenter
                         ? "כרטיס מתנגן עכשיו: השלט נשאר פעיל ברקע – צורך יותר סוללה, ועוצר מוזיקה שמתנגנת באייפון. במרכז הבקרה: + ← הוספת פקד ← חפש \"שלט\"."
                         : "במרכז הבקרה: + ← הוספת פקד ← חפש \"שלט\" (בלי השפעה על הסוללה).")
                }

                Section {
                    NavigationLink {
                        MaintenanceView()
                    } label: {
                        Label("תחזוקה (ניקוי, הפעלה מחדש)", systemImage: "wrench.and.screwdriver")
                    }
                    NavigationLink {
                        AppsManagerView()
                    } label: {
                        Label("אפליקציות ואחסון", systemImage: "internaldrive")
                    }
                    NavigationLink {
                        ADBSettings()
                    } label: {
                        Label("ADB – פתיחת אפליקציות מהאינטרנט", systemImage: "cable.connector")
                    }
                    Toggle("התראה להקלדה כשהשלט ברקע", isOn: Binding(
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
                } header: {
                    Text("סטרימר ומתקדם")
                } footer: {
                    Text(store.keyboardNotify
                         ? "התראת מקלדת: השלט נשאר מחובר ברקע כדי לשלוח התראה שאפשר להקליד בתוכה. זה צורך קצת יותר סוללה."
                         : "ניקוי, ניהול אפליקציות ופתיחת אפליקציות שהותקנו מהאינטרנט.")
                }

                Section {
                    HStack {
                        Text("גרסה")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("הגדרות")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("סיום") { dismiss() }
                }
            }
            .sheet(item: $pairTarget) { dev in
                PairingView(device: dev) { dismiss() }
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
        .preferredColorScheme(.dark)
    }

    private var sensitivityText: String {
        switch store.swipeSensitivity {
        case ..<0.3: return "נמוכה"
        case ..<0.7: return "בינונית"
        default: return "גבוהה"
        }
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
            dismiss()
        } else {
            pairTarget = saved
        }
    }
}
