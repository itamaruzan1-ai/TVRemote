import SwiftUI
import UIKit

struct TVDevice: Codable, Identifiable, Hashable {
    var id: String { host }
    var name: String
    var host: String
    var paired: Bool = false
}

struct AppShortcut: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// A package name (com.nuvio.tv) or a link (nuvio://, https://…)
    var link: String
    var symbol: String
    var colorHex: String
    /// Android package (used for the icon and to recognise the running app)
    var package: String? = nil
    /// File name of a custom icon image (in Documents/icons)
    var imageFile: String? = nil

    /// Package to use for icon lookups / matching.
    var effectivePackage: String? {
        if let p = package, !p.isEmpty { return p }
        let l = link.trimmingCharacters(in: .whitespaces)
        if !l.contains("://"), !l.hasPrefix("intent:"), l.contains(".") { return l }
        return nil
    }

    var launchLink: String {
        let l = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if l.contains("://") || l.hasPrefix("intent:") { return l }
        return "market://launch?id=\(l)"
    }

    var color: Color { Color(hex: colorHex) }
}

enum TileShape: String, Codable, CaseIterable, Identifiable {
    case square, banner
    var id: String { rawValue }
    var title: String { self == .square ? "ריבוע" : "באנר (כמו בטלוויזיה)" }
}

enum ControlStyle: String, Codable, CaseIterable, Identifiable {
    case touchpad, dpad
    var id: String { rawValue }
    var title: String { self == .touchpad ? "משטח מגע" : "חיצים" }
}

final class Store: ObservableObject {
    static let shared = Store()
    private let d = UserDefaults.standard

    @Published var devices: [TVDevice] { didSet { save(devices, "devices") } }
    @Published var defaultHost: String? { didSet { d.set(defaultHost, forKey: "defaultHost") } }
    @Published var shortcuts: [AppShortcut] { didSet { save(shortcuts, "shortcuts") } }
    @Published var style: ControlStyle { didSet { d.set(style.rawValue, forKey: "style") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var layout: [LayoutItem] { didSet { save(layout, "layout") } }
    @Published var appleStyle: Bool { didSet { d.set(appleStyle, forKey: "appleStyle") } }
    @Published var hardwareVolume: Bool { didSet { d.set(hardwareVolume, forKey: "hardwareVolume") } }
    @Published var showShortcutsTitle: Bool { didSet { d.set(showShortcutsTitle, forKey: "showShortcutsTitle") } }
    @Published var showAppNames: Bool { didSet { d.set(showAppNames, forKey: "showAppNames") } }
    @Published var centerShortcuts: Bool { didSet { d.set(centerShortcuts, forKey: "centerShortcuts") } }
    @Published var appleShortcuts: Bool { didSet { d.set(appleShortcuts, forKey: "appleShortcuts") } }
    @Published var tileShape: TileShape { didSet { d.set(tileShape.rawValue, forKey: "tileShape") } }

    var defaultDevice: TVDevice? {
        guard let h = defaultHost else { return nil }
        return devices.first { $0.host == h }
    }

    private init() {
        devices = Store.load([TVDevice].self, "devices") ?? []
        let ud = UserDefaults.standard
        defaultHost = ud.string(forKey: "defaultHost")
        shortcuts = Store.load([AppShortcut].self, "shortcuts") ?? Store.defaultShortcuts
        style = ControlStyle(rawValue: ud.string(forKey: "style") ?? "") ?? .touchpad
        haptics = ud.object(forKey: "haptics") as? Bool ?? true
        layout = Store.load([LayoutItem].self, "layout") ?? Grid.defaultLayout
        appleStyle = ud.object(forKey: "appleStyle") as? Bool ?? false
        hardwareVolume = ud.object(forKey: "hardwareVolume") as? Bool ?? true
        showShortcutsTitle = ud.object(forKey: "showShortcutsTitle") as? Bool ?? true
        showAppNames = ud.object(forKey: "showAppNames") as? Bool ?? true
        centerShortcuts = ud.object(forKey: "centerShortcuts") as? Bool ?? false
        appleShortcuts = ud.object(forKey: "appleShortcuts") as? Bool ?? true
        tileShape = TileShape(rawValue: ud.string(forKey: "tileShape") ?? "") ?? .square

        // Fill in packages for the built-in shortcuts (older versions didn't store them).
        for i in shortcuts.indices where shortcuts[i].package == nil {
            if let p = Store.knownPackages[shortcuts[i].link] { shortcuts[i].package = p }
        }
    }

    static let knownPackages: [String: String] = [
        "nuvio://": "com.nuvio.tv",
        "https://www.youtube.com": "com.google.android.youtube.tv",
        "https://www.netflix.com/title": "com.netflix.ninja",
        "https://www.disneyplus.com": "com.disney.disneyplus",
        "https://app.primevideo.com": "com.amazon.amazonvideo.livingroom",
        "spotify://": "com.spotify.tv.android",
    ]

    func shortcut(forPackage pkg: String) -> AppShortcut? {
        shortcuts.first { $0.effectivePackage == pkg }
    }

    static let defaultShortcuts: [AppShortcut] = [
        AppShortcut(name: "Nuvio", link: "nuvio://", symbol: "play.rectangle.fill", colorHex: "#7C4DFF", package: "com.nuvio.tv"),
        AppShortcut(name: "YouTube", link: "https://www.youtube.com", symbol: "play.fill", colorHex: "#FF0033", package: "com.google.android.youtube.tv"),
        AppShortcut(name: "Netflix", link: "https://www.netflix.com/title", symbol: "n.square.fill", colorHex: "#B20710", package: "com.netflix.ninja"),
    ]

    func upsert(_ dev: TVDevice) {
        if let i = devices.firstIndex(where: { $0.host == dev.host }) {
            var merged = dev
            merged.paired = dev.paired || devices[i].paired
            devices[i] = merged
        } else {
            devices.append(dev)
        }
    }

    func setPaired(_ host: String, _ paired: Bool) {
        if let i = devices.firstIndex(where: { $0.host == host }) { devices[i].paired = paired }
    }

    func makeDefault(_ dev: TVDevice) {
        upsert(dev)
        defaultHost = dev.host
    }

    func remove(_ host: String) {
        devices.removeAll { $0.host == host }
        if defaultHost == host { defaultHost = devices.first?.host }
    }

    private func save<T: Encodable>(_ v: T, _ key: String) {
        if let data = try? JSONEncoder().encode(v) { d.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ t: T.Type, _ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(t, from: data)
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0x7C4DFF
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }

    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X",
                      Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
}
