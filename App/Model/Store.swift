import SwiftUI
import UIKit

struct TVDevice: Codable, Identifiable, Hashable {
    var id: String { host }
    var name: String
    var host: String
    var paired: Bool = false
    /// What the TV itself says it is (its Bluetooth address). It stays the same when the router gives it another IP.
    var tag: String? = nil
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

enum AppleVolume: String, Codable, CaseIterable, Identifiable {
    case bar, side, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bar: return "לרוחב בתוך המשטח"
        case .side: return "לאורך בצד שמאל"
        case .none: return "רק כפתורי הטלפון"
        }
    }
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
    @Published var liquidGlass: Bool { didSet { d.set(liquidGlass, forKey: "liquidGlass") } }
    @Published var appleStyle: Bool { didSet { d.set(appleStyle, forKey: "appleStyle") } }
    @Published var hardwareVolume: Bool { didSet { d.set(hardwareVolume, forKey: "hardwareVolume") } }
    @Published var showShortcutsTitle: Bool { didSet { d.set(showShortcutsTitle, forKey: "showShortcutsTitle") } }
    @Published var showAppNames: Bool { didSet { d.set(showAppNames, forKey: "showAppNames") } }
    @Published var centerShortcuts: Bool { didSet { d.set(centerShortcuts, forKey: "centerShortcuts") } }
    @Published var appleShortcuts: Bool { didSet { d.set(appleShortcuts, forKey: "appleShortcuts") } }
    @Published var tileShape: TileShape { didSet { d.set(tileShape.rawValue, forKey: "tileShape") } }
    @Published var appleVolume: AppleVolume { didSet { d.set(appleVolume.rawValue, forKey: "appleVolume") } }
    @Published var buttonScale: Double { didSet { d.set(buttonScale, forKey: "buttonScale") } }
    /// 0 = slow/less sensitive … 1 = very sensitive
    @Published var swipeSensitivity: Double { didSet { d.set(swipeSensitivity, forKey: "swipeSensitivity") } }
    /// seconds between repeated steps while holding
    @Published var repeatInterval: Double { didSet { d.set(repeatInterval, forKey: "repeatInterval") } }
    @Published var useADB: Bool { didSet { d.set(useADB, forKey: "useADB") } }
    @Published var nowPlaying: Bool { didSet { d.set(nowPlaying, forKey: "nowPlaying") } }
    @Published var traktClientID: String { didSet { d.set(traktClientID, forKey: "traktClientID") } }
    @Published var traktSecret: String { didSet { d.set(traktSecret, forKey: "traktSecret") } }
    @Published var traktAccess: String { didSet { d.set(traktAccess, forKey: "traktAccess") } }
    @Published var traktRefresh: String { didSet { d.set(traktRefresh, forKey: "traktRefresh") } }
    @Published var tmdbKey: String { didSet { d.set(tmdbKey, forKey: "tmdbKey") } }
    @Published var boostBeforeLaunch: Bool { didSet { d.set(boostBeforeLaunch, forKey: "boostBeforeLaunch") } }
    @Published var autoClean: Bool { didSet { d.set(autoClean, forKey: "autoClean") } }
    @Published var autoCleanHours: Int { didSet { d.set(autoCleanHours, forKey: "autoCleanHours") } }
    @Published var fastAnimations: Bool { didSet { d.set(fastAnimations, forKey: "fastAnimations") } }
    @Published var siriAutoPlay: Bool { didSet { d.set(siriAutoPlay, forKey: "siriAutoPlay") } }
    @Published var autoKeyboard: Bool { didSet { d.set(autoKeyboard, forKey: "autoKeyboard") } }
    @Published var playRescue: Bool { didSet { d.set(playRescue, forKey: "playRescue") } }
    @Published var keyboardNotify: Bool { didSet { d.set(keyboardNotify, forKey: "keyboardNotify") } }
    /// The small island counts down to the end instead of telling when it is.
    @Published var islandShowsLeft: Bool { didSet { d.set(islandShowsLeft, forKey: "islandShowsLeft") } }
    /// Opens the island for a moment two minutes before an episode ends.
    @Published var islandNudge: Bool { didSet { d.set(islandNudge, forKey: "islandNudge") } }
    /// The end time in the Dynamic Island, instead of Apple's player card.
    @Published var islandEndTime: Bool { didSet { d.set(islandEndTime, forKey: "islandEndTime") } }
    @Published var nowPlayingCenter: Bool { didSet { d.set(nowPlayingCenter, forKey: "nowPlayingCenter") } }
    @Published var siriDelayCold: Double { didSet { d.set(siriDelayCold, forKey: "siriDelayCold") } }
    @Published var siriDelayWarm: Double { didSet { d.set(siriDelayWarm, forKey: "siriDelayWarm") } }
    var lastAutoClean: Date? {
        get { d.object(forKey: "lastAutoClean") as? Date }
        set { d.set(newValue, forKey: "lastAutoClean") }
    }

    /// Swipe distance (points) for one step.
    var swipeThreshold: CGFloat { CGFloat(56 - swipeSensitivity * 36) }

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
        appleVolume = AppleVolume(rawValue: ud.string(forKey: "appleVolume") ?? "") ?? .bar
        buttonScale = ud.object(forKey: "buttonScale") as? Double ?? 1.0
        swipeSensitivity = ud.object(forKey: "swipeSensitivity") as? Double ?? 0.45
        repeatInterval = ud.object(forKey: "repeatInterval") as? Double ?? 0.4
        useADB = ud.bool(forKey: "useADB")
        nowPlaying = ud.object(forKey: "nowPlaying") as? Bool ?? true
        traktClientID = ud.string(forKey: "traktClientID") ?? ""
        traktSecret = ud.string(forKey: "traktSecret") ?? ""
        traktAccess = ud.string(forKey: "traktAccess") ?? ""
        traktRefresh = ud.string(forKey: "traktRefresh") ?? ""
        let savedTMDB = (ud.string(forKey: "tmdbKey") ?? "").trimmingCharacters(in: .whitespaces)
        tmdbKey = savedTMDB.isEmpty ? Store.builtInTMDBKey : savedTMDB
        boostBeforeLaunch = ud.bool(forKey: "boostBeforeLaunch")
        liquidGlass = ud.object(forKey: "liquidGlass") as? Bool ?? true
        autoClean = ud.bool(forKey: "autoClean")
        autoCleanHours = ud.object(forKey: "autoCleanHours") as? Int ?? 6
        fastAnimations = ud.bool(forKey: "fastAnimations")
        siriAutoPlay = ud.object(forKey: "siriAutoPlay") as? Bool ?? true
        autoKeyboard = ud.object(forKey: "autoKeyboard") as? Bool ?? true
        playRescue = ud.object(forKey: "playRescue") as? Bool ?? true
        keyboardNotify = ud.bool(forKey: "keyboardNotify")
        nowPlayingCenter = ud.bool(forKey: "nowPlayingCenter")
        islandShowsLeft = ud.bool(forKey: "islandShowsLeft")
        islandNudge = ud.object(forKey: "islandNudge") as? Bool ?? true
        islandEndTime = ud.object(forKey: "islandEndTime") as? Bool ?? true
        siriDelayCold = ud.object(forKey: "siriDelayCold") as? Double ?? 11
        siriDelayWarm = ud.object(forKey: "siriDelayWarm") as? Double ?? 4

        // Fill in packages for the built-in shortcuts (older versions didn't store them).
        for i in shortcuts.indices where shortcuts[i].package == nil {
            if let p = Store.knownPackages[shortcuts[i].link] { shortcuts[i].package = p }
        }
    }

    /// Gabriel's own TMDB key (private project) – used when no other key is set.
    static let builtInTMDBKey = "cec4c021a8399b5679d58056647adc22"

    static let knownPackages: [String: String] = [
        "nuvio://": "com.nuvio.tv",
        "popcorn://open": "com.ozan.popcorn",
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
            merged.tag = dev.tag ?? devices[i].tag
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

    /// The same TVs at new addresses, all at once, since two may have changed places. They stay paired: the TV knows the phone, not the other way round.
    func move(_ moves: [(host: String, to: TVDevice)]) {
        var list: [TVDevice] = [], home = defaultHost, lost = 0
        for old in devices {
            if let m = moves.first(where: { $0.host == old.host })?.to {
                let there = devices.first { $0.host == m.host && ($0.name == old.name || $0.name == m.name || ($0.tag != nil && $0.tag == m.tag)) }
                if old.host == defaultHost { home = m.host }
                guard !list.contains(where: { $0.host == m.host }) else { continue }
                list.append(TVDevice(name: there?.name ?? (old.name.hasPrefix("Mi Box (") ? m.name : old.name), host: m.host,
                                     paired: old.paired || there?.paired == true, tag: m.tag ?? there?.tag ?? old.tag))
            } else if let m = moves.first(where: { $0.to.host == old.host })?.to {
                // Listed twice, or another TV whose address was taken: that one waits here until it is found.
                if old.name == m.name || (old.tag != nil && old.tag == m.tag) || moves.contains(where: { v in v.to.host == old.host && devices.contains { $0.host == v.host && $0.name == old.name } }) { continue }
                lost += 1
                var d = old
                d.host = "0.0.0.\(lost)"
                if old.host == defaultHost { home = d.host }
                list.append(d)
            } else {
                list.append(old)
            }
        }
        devices = list
        if home != defaultHost { defaultHost = home }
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
