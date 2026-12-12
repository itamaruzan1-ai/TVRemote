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
                    NavigationLink {
                        ShortcutsEditor()
                    } label: {
                        Label("קיצורי דרך לאפליקציות", systemImage: "square.grid.2x2.fill")
                    }
                } header: {
                    Text("גישה מהירה לאפליקציות")
                }

                Section("שלט") {
                    Picker("ניווט", selection: $store.style) {
                        ForEach(ControlStyle.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("רטט בלחיצה", isOn: $store.haptics)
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
