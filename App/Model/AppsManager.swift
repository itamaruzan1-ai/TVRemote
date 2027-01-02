import Foundation
import SwiftUI

enum Risk: Int, Comparable {
    case safe, caution, locked
    static func < (a: Risk, b: Risk) -> Bool { a.rawValue < b.rawValue }

    var title: String {
        switch self {
        case .safe: return "בטוח"
        case .caution: return "מסוכן – יש לבדוק לפני"
        case .locked: return "נעול – רכיב מערכת"
        }
    }
    var color: Color {
        switch self {
        case .safe: return .green
        case .caution: return .orange
        case .locked: return .gray
        }
    }
}

struct TVApp: Identifiable, Equatable {
    var id: String { package }
    let package: String
    let system: Bool
    var appBytes: Int64 = 0
    var dataBytes: Int64 = 0
    var cacheBytes: Int64 = 0
    var total: Int64 { appBytes + dataBytes + cacheBytes }
    var risk: Risk
    var note: String?
}

struct FolderItem: Identifiable, Equatable {
    var id: String { path }
    let path: String
    let kb: Int64
    var name: String { (path as NSString).lastPathComponent }
    var risk: Risk
}

/// Lists apps and storage on the streamer (via ADB) and classifies what is safe to remove.
@MainActor
final class AppsManager: ObservableObject {
    static let shared = AppsManager()

    @Published private(set) var apps: [TVApp] = []
    @Published private(set) var folders: [FolderItem] = []
    @Published private(set) var removedSystem: [String] = UserDefaults.standard.stringArray(forKey: "removedSystemApps") ?? []
    @Published private(set) var loading = false
    @Published var names: [String: String] = [:]
    @Published private(set) var versions: [String: String] = [:]
    @Published var message: String?

    private var host: String? { Store.shared.defaultDevice?.host }

    // MARK: classification

    /// System apps that are known to be safe to remove on Android TV / Mi Box (can be restored).
    static let bloat: [String: String] = [
        "com.google.android.youtube.tvmusic": "YouTube Music",
        "com.google.android.play.games": "Google Play Games",
        "com.google.android.videos": "Google TV / Play סרטים",
        "com.google.android.tvrecommendations": "המלצות במסך הבית",
        "com.google.android.feedback": "שליחת משוב לגוגל",
        "com.google.android.tv.bugreportsender": "שליחת דוחות תקלה",
        "com.google.android.marvin.talkback": "TalkBack (נגישות)",
        "com.android.printspooler": "הדפסה",
        "com.google.android.backdrop": "שומר מסך Backdrop",
        "com.google.android.apps.tv.dreamx": "שומר מסך",
        "com.amazon.amazonvideo.livingroom": "Prime Video",
        "com.netflix.ninja": "Netflix",
        "com.google.android.youtube.tv": "YouTube",
        "com.google.android.youtube.tvkids": "YouTube Kids",
        "com.spotify.tv.android": "Spotify",
        "com.disney.disneyplus": "Disney+",
        "com.google.android.apps.tv.launcherx.coreservices": "",
        "com.google.android.partnersetup": "",
        "com.google.android.syncadapters.calendar": "סנכרון יומן",
        "com.google.android.syncadapters.contacts": "סנכרון אנשי קשר",
    ]

    /// Removing these is possible but can break features – the user is warned.
    static let caution: [String: String] = [
        "com.android.vending": "חנות Google Play – בלעדיה אין עדכונים ופתיחה לפי שם חבילה",
        "com.google.android.apps.mediashell": "Chromecast מובנה – בלעדיו אין העברה מהטלפון",
        "com.google.android.katniss": "Google Assistant וחיפוש קולי",
        "com.google.android.tts": "המרת טקסט לדיבור",
        "com.google.android.webview": "WebView – אפליקציות רבות צריכות אותו",
        "com.android.chrome": "",
    ]

    static func classify(_ pkg: String, system: Bool) -> (Risk, String?) {
        if !system { return (.safe, "אפליקציה שהותקנה – אפשר להסיר") }
        if let n = caution[pkg] { return (.caution, n.isEmpty ? nil : n) }
        if bloat[pkg] != nil { return (.safe, "אפליקציית מערכת מיותרת – אפשר להסיר ולהחזיר") }
        let lockedExact: Set<String> = [
            "android", "com.google.android.gms", "com.google.android.gsf",
            "com.google.android.tvlauncher", "com.google.android.apps.tv.launcherx",
            "com.google.android.tv.remote.service", "com.google.android.leanbacklauncher",
            "com.google.android.leanback.ime", "com.google.android.inputmethod.latin",
            "com.google.android.packageinstaller", "com.google.android.permissioncontroller",
            "com.google.android.networkstack", "com.google.android.modulemetadata",
            "com.google.android.tungsten.setupwraith", "com.google.android.tvsetup",
            "com.google.android.apps.tv.settings", "com.google.android.tv.frameworkpackagestubs",
        ]
        let lockedPrefixes = ["com.android.", "com.google.android.ext.", "com.google.android.gms.",
                              "com.amlogic", "com.droidlogic", "com.mediatek", "com.google.android.overlay",
                              "com.google.android.networkstack", "com.google.android.providers"]
        if lockedExact.contains(pkg) || lockedPrefixes.contains(where: { pkg.hasPrefix($0) }) || pkg.contains(".providers.")
            || pkg.contains("overlay") || pkg.contains("bluetooth") || pkg.contains("wifi") {
            return (.locked, "רכיב מערכת פנימי – נעול")
        }
        return (.caution, "אפליקציית מערכת לא מוכרת – כדאי לבדוק לפני הסרה")
    }

    // MARK: loading

    func load() async {
        guard let host, !loading else { return }
        loading = true
        defer { loading = false }
        let cmd = "echo '#3'; pm list packages -3; echo '#S'; pm list packages -s; echo '#D'; dumpsys diskstats"
        guard let out = await ADB.shared.shell(cmd, host: host, timeout: 25) else {
            message = "לא הצלחתי להתחבר דרך ADB"
            return
        }
        var section = ""
        var third = Set<String>(), sys = Set<String>()
        var names: [String] = [], appSz: [Int64] = [], dataSz: [Int64] = [], cacheSz: [Int64] = []

        func arr(_ l: String) -> [String] {
            guard let a = l.firstIndex(of: "["), let b = l.lastIndex(of: "]") else { return [] }
            return l[l.index(after: a)..<b].split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }

        for raw in out.split(separator: "\n") {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l == "#3" || l == "#S" || l == "#D" { section = l; continue }
            if l.hasPrefix("package:") {
                let p = String(l.dropFirst(8))
                if section == "#3" { third.insert(p) } else if section == "#S" { sys.insert(p) }
            } else if l.hasPrefix("Package Names:") { names = arr(l) }
            else if l.hasPrefix("App Sizes:") { appSz = arr(l).map { Int64($0) ?? 0 } }
            else if l.hasPrefix("App Data Sizes:") { dataSz = arr(l).map { Int64($0) ?? 0 } }
            else if l.hasPrefix("Cache Sizes:") { cacheSz = arr(l).map { Int64($0) ?? 0 } }
        }

        var sizes: [String: (Int64, Int64, Int64)] = [:]
        for (i, n) in names.enumerated() {
            sizes[n] = (i < appSz.count ? appSz[i] : 0, i < dataSz.count ? dataSz[i] : 0, i < cacheSz.count ? cacheSz[i] : 0)
        }

        var list: [TVApp] = []
        for p in third.union(sys) {
            let isSys = !third.contains(p)
            let (risk, note) = Self.classify(p, system: isSys)
            let s = sizes[p] ?? (0, 0, 0)
            list.append(TVApp(package: p, system: isSys, appBytes: s.0, dataBytes: s.1, cacheBytes: s.2, risk: risk, note: note))
        }
        apps = list.sorted { $0.total > $1.total }

        for a in apps where self.names[a.package] == nil {
            if let n = Self.bloat[a.package], !n.isEmpty { self.names[a.package] = n }
        }
        Task { await self.lookupNames() }
        await loadVersions()
        await loadFolders()
    }

    /// "Package [com.x] (1a2b):" and below it "versionName=1.73". An updated system app stands there a second time with its
    /// old version, so the first one counts.
    func loadVersions() async {
        guard let host, let out = await ADB.shared.shell("dumpsys package packages | grep -E '^ *Package \\[|versionName='", host: host, timeout: 25) else { return }
        var found: [String: String] = [:], now: String?
        for raw in out.split(separator: "\n") {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("Package ["), let end = l.firstIndex(of: "]") {
                now = String(l[l.index(l.startIndex, offsetBy: 9)..<end])
            } else if l.hasPrefix("versionName="), let p = now {
                let v = String(l.dropFirst(12))
                if found[p] == nil, !v.isEmpty, v != "null" { found[p] = v }
                now = nil
            }
        }
        if !found.isEmpty { versions = found }
    }

    private func lookupNames() async {
        let targets = apps.filter { !$0.system || Self.bloat[$0.package] != nil }.map(\.package)
        for p in targets where names[p] == nil {
            if let r = await IconService.lookup(package: p) { names[p] = r.name }
        }
    }

    func loadFolders() async {
        guard let host else { return }
        guard let out = await ADB.shared.shell("du -sk /sdcard/* /sdcard/Download/* 2>/dev/null", host: host, timeout: 30) else { return }
        var list: [FolderItem] = []
        for raw in out.split(separator: "\n") {
            let parts = raw.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, let kb = Int64(parts[0].trimmingCharacters(in: .whitespaces)) else { continue }
            let path = String(parts[1])
            let name = (path as NSString).lastPathComponent
            let risk: Risk
            if name == "Android" || path == "/sdcard/Download" { risk = .locked }
            else if path.hasPrefix("/sdcard/Download/") || ["Movies", "Pictures", "DCIM", "Music"].contains(name) { risk = .safe }
            else { risk = .caution }
            list.append(FolderItem(path: path, kb: kb, risk: risk))
        }
        folders = list.filter { $0.kb > 0 }.sorted { $0.kb > $1.kb }
    }

    // MARK: actions

    private func run(_ cmd: String) async -> String {
        guard let host else { return "" }
        return await ADB.shared.shell(cmd, host: host, timeout: 40) ?? ""
    }

    func remove(_ app: TVApp) async -> Bool {
        guard app.risk != .locked else { return false }
        let p = app.package
        let out: String
        if app.system {
            out = await run("pm uninstall -k --user 0 \(p)")
            if out.contains("Success") {
                removedSystem.append(p)
                UserDefaults.standard.set(removedSystem, forKey: "removedSystemApps")
            }
        } else {
            out = await run("pm uninstall \(p)")
        }
        let ok = out.contains("Success")
        message = ok ? "הוסר: \(names[p] ?? p)" : "ההסרה נכשלה: \(out.trimmingCharacters(in: .whitespacesAndNewlines))"
        if ok { apps.removeAll { $0.package == p } }
        return ok
    }

    func restore(_ p: String) async {
        let out = await run("cmd package install-existing \(p)")
        if out.lowercased().contains("installed") {
            removedSystem.removeAll { $0 == p }
            UserDefaults.standard.set(removedSystem, forKey: "removedSystemApps")
            message = "הוחזר: \(names[p] ?? p)"
            await load()
        } else {
            message = "השחזור נכשל: \(out)"
        }
    }

    func forceStop(_ app: TVApp) async {
        _ = await run("am force-stop \(app.package)")
        message = "נסגר: \(names[app.package] ?? app.package)"
    }

    func clearData(_ app: TVApp) async {
        guard app.risk != .locked else { return }
        let out = await run("pm clear \(app.package)")
        message = out.contains("Success") ? "הנתונים נמחקו: \(names[app.package] ?? app.package)" : "המחיקה נכשלה"
        await load()
    }

    func delete(_ f: FolderItem) async {
        guard f.risk != .locked, f.path.hasPrefix("/sdcard/"), !f.path.contains("..") else { return }
        let escaped = f.path.replacingOccurrences(of: "'", with: "'\\''")
        _ = await run("rm -rf '\(escaped)'")
        message = "נמחק: \(f.name)"
        await loadFolders()
    }
}

extension Int64 {
    var bytesText: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
