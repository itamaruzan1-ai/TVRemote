import Foundation

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case touchpad, dpad, volume, shortcuts, app
    case back, home, playPause, mute, power, keyboard
    case rewind, fastForward, captions, info, search, tvSettings, boost, screenshot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .touchpad: return "משטח מגע"
        case .dpad: return "חיצים"
        case .volume: return "ווליום"
        case .shortcuts: return "גישה מהירה"
        case .app: return "אפליקציה"
        case .back: return "חזרה"
        case .home: return "בית"
        case .playPause: return "נגן/השהה"
        case .mute: return "השתקה"
        case .power: return "הדלקה/כיבוי"
        case .keyboard: return "מקלדת"
        case .rewind: return "אחורה"
        case .fastForward: return "קדימה"
        case .captions: return "כתוביות"
        case .info: return "מידע"
        case .search: return "חיפוש"
        case .tvSettings: return "הגדרות טלוויזיה"
        case .boost: return "ניקוי זיכרון"
        case .screenshot: return "צילום מסך"
        }
    }

    var symbol: String {
        switch self {
        case .touchpad: return "hand.draw"
        case .dpad: return "dpad"
        case .volume: return "speaker.wave.2.fill"
        case .shortcuts: return "square.grid.2x2.fill"
        case .app: return "app.fill"
        case .back: return "chevron.left"
        case .home: return "house.fill"
        case .playPause: return "playpause.fill"
        case .mute: return "speaker.slash.fill"
        case .power: return "power"
        case .keyboard: return "keyboard"
        case .rewind: return "backward.fill"
        case .fastForward: return "forward.fill"
        case .captions: return "captions.bubble"
        case .info: return "info.circle"
        case .search: return "magnifyingglass"
        case .tvSettings: return "gearshape"
        case .boost: return "sparkles"
        case .screenshot: return "camera.viewfinder"
        }
    }

    /// Key for simple button widgets.
    var key: Key? {
        switch self {
        case .back: return .back
        case .home: return .home
        case .playPause: return .playPause
        case .mute: return .mute
        case .power: return .power
        case .rewind: return .rewind
        case .fastForward: return .fastForward
        case .captions: return .captions
        case .info: return .info
        case .search: return .search
        case .tvSettings: return .settings
        default: return nil
        }
    }

    var repeats: Bool { self == .rewind || self == .fastForward }

    var isButton: Bool { key != nil || self == .keyboard }

    var minSize: (w: Int, h: Int) {
        switch self {
        case .touchpad, .dpad: return (2, 2)
        case .volume: return (1, 2)
        default: return (1, 1)
        }
    }

    var maxSize: (w: Int, h: Int) {
        switch self {
        case .touchpad: return (Grid.cols, Grid.rows)
        case .dpad: return (Grid.cols, 6)
        case .volume: return (Grid.cols, 6)
        case .shortcuts: return (Grid.cols, 5)
        case .app: return (Grid.cols, 3)
        default: return (Grid.cols, 2)
        }
    }

    var defaultSize: (w: Int, h: Int) {
        switch self {
        case .touchpad: return (4, 4)
        case .dpad: return (3, 3)
        case .volume: return (1, 2)
        case .shortcuts: return (4, 1)
        case .app: return (1, 1)
        default: return (1, 1)
        }
    }

    /// Kinds offered in the "add widget" gallery (app widgets are listed separately).
    static var gallery: [WidgetKind] {
        [.touchpad, .dpad, .volume, .shortcuts, .back, .home, .playPause, .mute, .power,
         .keyboard, .rewind, .fastForward, .captions, .info, .search, .tvSettings, .boost, .screenshot]
    }
}

struct LayoutItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: WidgetKind
    var x: Int
    var y: Int
    var w: Int
    var h: Int
    var appID: UUID? = nil

    func overlaps(_ o: LayoutItem) -> Bool {
        x < o.x + o.w && o.x < x + w && y < o.y + o.h && o.y < y + h
    }
}

enum Grid {
    static let cols = 4
    static let rows = 9

    static func fits(_ item: LayoutItem, in items: [LayoutItem]) -> Bool {
        guard item.x >= 0, item.y >= 0, item.x + item.w <= cols, item.y + item.h <= rows else { return false }
        return !items.contains { $0.id != item.id && $0.overlaps(item) }
    }

    /// First free spot for a new widget of the given size (shrinks to the minimum if needed).
    static func place(_ kind: WidgetKind, appID: UUID? = nil, in items: [LayoutItem]) -> LayoutItem? {
        let sizes = [kind.defaultSize, kind.minSize]
        for s in sizes {
            for y in 0...(rows - s.h) {
                for x in 0...(cols - s.w) {
                    let it = LayoutItem(kind: kind, x: x, y: y, w: s.w, h: s.h, appID: appID)
                    if fits(it, in: items) { return it }
                }
            }
        }
        return nil
    }

    static let defaultLayout: [LayoutItem] = [
        LayoutItem(kind: .touchpad, x: 0, y: 0, w: 4, h: 4),
        LayoutItem(kind: .rewind, x: 0, y: 4, w: 1, h: 1),
        LayoutItem(kind: .keyboard, x: 1, y: 4, w: 1, h: 1),
        LayoutItem(kind: .search, x: 2, y: 4, w: 1, h: 1),
        LayoutItem(kind: .fastForward, x: 3, y: 4, w: 1, h: 1),
        LayoutItem(kind: .back, x: 0, y: 5, w: 1, h: 1),
        LayoutItem(kind: .home, x: 1, y: 5, w: 1, h: 1),
        LayoutItem(kind: .mute, x: 2, y: 5, w: 1, h: 1),
        LayoutItem(kind: .volume, x: 3, y: 5, w: 1, h: 2),
        LayoutItem(kind: .playPause, x: 0, y: 6, w: 2, h: 1),
        LayoutItem(kind: .captions, x: 2, y: 6, w: 1, h: 1),
        LayoutItem(kind: .shortcuts, x: 0, y: 7, w: 4, h: 2),
    ]
}
