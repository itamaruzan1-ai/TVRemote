import SwiftUI

struct AppsManagerView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var mgr = AppsManager.shared
    @ObservedObject private var icons = PackageIcons.shared
    @State private var filter: Filter = .installed
    @State private var search = ""
    @State private var pending: PendingAction?

    enum Filter: String, CaseIterable, Identifiable {
        case installed, system, files
        var id: String { rawValue }
        var title: String {
            switch self {
            case .installed: return "שהותקנו"
            case .system: return "מערכת"
            case .files: return "קבצים"
            }
        }
    }

    struct PendingAction: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let dangerous: Bool
        let run: () async -> Void
    }

    var body: some View {
        List {
            Section {
                Picker("", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if let msg = mgr.message {
                    Text(msg).font(.footnote).foregroundStyle(.green)
                }
            } footer: {
                Text("🟢 בטוח · 🟠 מסוכן – יש לבדוק לפני (עדיין אפשר) · 🔒 נעול – רכיב מערכת שאסור לגעת בו. גדלים לפי הנתונים האחרונים של הסטרימר.")
            }

            if mgr.loading && mgr.apps.isEmpty {
                HStack { ProgressView(); Text("טוען מהסטרימר…") }
            }

            switch filter {
            case .installed: appsSection(mgr.apps.filter { !$0.system })
            case .system: systemSection
            case .files: filesSection
            }
        }
        .searchable(text: $search, prompt: "חיפוש")
        .navigationTitle("אפליקציות ואחסון")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await mgr.load() }
        .task { if mgr.apps.isEmpty { await mgr.load() } else { await mgr.loadVersions() } }
        .alert(item: $pending) { p in
            Alert(title: Text(p.title),
                  message: Text(p.message),
                  primaryButton: .destructive(Text(p.dangerous ? "אני מבין, המשך" : "אישור")) { Task { await p.run() } },
                  secondaryButton: .cancel(Text("ביטול")))
        }
    }

    private func matches(_ a: TVApp) -> Bool {
        search.isEmpty || a.package.localizedCaseInsensitiveContains(search) ||
            (mgr.names[a.package]?.localizedCaseInsensitiveContains(search) ?? false)
    }

    @ViewBuilder
    private func appsSection(_ list: [TVApp]) -> some View {
        let shown = list.filter(matches)
        Section("\(shown.count) אפליקציות · \(shown.reduce(0) { $0 + $1.total }.bytesText)") {
            ForEach(shown) { a in row(a) }
        }
    }

    @ViewBuilder
    private var systemSection: some View {
        if !mgr.removedSystem.isEmpty {
            Section("הוסרו (אפשר להחזיר)") {
                ForEach(mgr.removedSystem, id: \.self) { p in
                    HStack {
                        Text(mgr.names[p] ?? p).lineLimit(1)
                        Spacer()
                        Button("החזרה") { Task { await mgr.restore(p) } }
                            .buttonStyle(.bordered)
                    }
                }
            }
        }
        let sys = mgr.apps.filter { $0.system && matches($0) }
        Section("מיותרות – בטוח להסיר") { ForEach(sys.filter { $0.risk == .safe }) { row($0) } }
        Section("מסוכן – יש לבדוק לפני") { ForEach(sys.filter { $0.risk == .caution }) { row($0) } }
        Section("נעולות – רכיבי מערכת") { ForEach(sys.filter { $0.risk == .locked }) { row($0) } }
    }

    @ViewBuilder
    private var filesSection: some View {
        Section {
            ForEach(mgr.folders.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { f in
                HStack(spacing: 12) {
                    Image(systemName: f.path.hasPrefix("/sdcard/Download/") ? "doc" : "folder")
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).lineLimit(1)
                        Text(f.path).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                    Spacer()
                    Text((f.kb * 1024).bytesText).font(.caption).foregroundStyle(.secondary)
                    riskBadge(f.risk)
                }
                .swipeActions {
                    if f.risk != .locked {
                        Button(role: .destructive) {
                            pending = PendingAction(
                                title: "למחוק את \(f.name)?",
                                message: f.risk == .caution ? "⚠️ זו תיקייה של אפליקציה או של המערכת. מחיקה עלולה למחוק הגדרות או הורדות. יש לבדוק לפני." : "הקובץ/התיקייה יימחקו לצמיתות.",
                                dangerous: f.risk == .caution) { await mgr.delete(f) }
                        } label: { Label("מחיקה", systemImage: "trash") }
                    }
                }
            }
        } header: {
            Text("זיכרון פנימי (sdcard)")
        } footer: {
            Text("החלק שמאלה על שורה כדי למחוק. התיקייה Android נעולה.")
        }
    }

    private func row(_ a: TVApp) -> some View {
        HStack(spacing: 12) {
            Group {
                if let img = icons.image(for: a.package) {
                    Image(uiImage: img).resizable()
                } else {
                    Image(systemName: a.system ? "gearshape.fill" : "app.fill")
                        .resizable().scaledToFit().padding(8)
                        .foregroundStyle(.secondary)
                        .background(Color.white.opacity(0.06))
                }
            }
            .frame(width: 38, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(mgr.names[a.package] ?? a.package).lineLimit(1)
                Text(a.package).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    .environment(\.layoutDirection, .leftToRight)
                if let v = mgr.versions[a.package] {
                    // The number reads from left to right, also beside Hebrew.
                    Text("גרסה \u{2066}\(v)\u{2069}").font(.caption2.weight(.semibold)).foregroundStyle(.primary.opacity(0.8)).lineLimit(1)
                }
                if a.total > 0 {
                    Text("אפליקציה \(a.appBytes.bytesText) · נתונים \(a.dataBytes.bytesText) · מטמון \(a.cacheBytes.bytesText)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                if a.total > 0 { Text(a.total.bytesText).font(.caption.bold()) }
                riskBadge(a.risk)
            }
        }
        .contextMenu { if a.risk != .locked { actions(a) } }
        .swipeActions { if a.risk != .locked { actions(a) } }
    }

    @ViewBuilder
    private func actions(_ a: TVApp) -> some View {
        let name = mgr.names[a.package] ?? a.package
        Button(role: .destructive) {
            pending = PendingAction(
                title: "להסיר את \(name)?",
                message: (a.risk == .caution ? "⚠️ \(a.note ?? "אפליקציית מערכת")\n\n" : "")
                    + (a.system ? "אפליקציית מערכת: אפשר להחזיר אותה אחר כך מהרשימה \"הוסרו\"." : "האפליקציה תוסר מהסטרימר."),
                dangerous: a.risk == .caution) { _ = await mgr.remove(a) }
        } label: { Label("הסרה", systemImage: "trash") }
        Button {
            pending = PendingAction(
                title: "למחוק את הנתונים של \(name)?",
                message: "מוחק את כל הנתונים וההגדרות של האפליקציה (כולל התחברויות). האפליקציה עצמה נשארת.",
                dangerous: true) { await mgr.clearData(a) }
        } label: { Label("מחיקת נתונים", systemImage: "eraser") }
        .tint(.orange)
        Button {
            Task { await mgr.forceStop(a) }
        } label: { Label("עצירה", systemImage: "stop.circle") }
        .tint(.gray)
    }

    private func riskBadge(_ r: Risk) -> some View {
        Group {
            switch r {
            case .safe: Image(systemName: "checkmark.shield.fill").foregroundStyle(.green)
            case .caution: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .locked: Image(systemName: "lock.fill").foregroundStyle(.gray)
            }
        }
        .font(.caption)
        .accessibilityLabel(r.title)
    }
}
