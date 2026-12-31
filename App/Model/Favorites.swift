import Foundation

/// When each title of a list was changed, removals too. The devices of a home compare it, and the later change counts.
struct Ledger: Codable {
    struct Line: Codable {
        var date: Date                  // of the change itself, wherever it was made
        var came: Date                  // when it was heard here: from then on it is told to the others
        var removed: MediaMatch?
    }
    var lines: [String: Line] = [:]

    init(_ key: String) {
        if let d = UserDefaults.standard.data(forKey: key), let l = try? JSONDecoder().decode([String: Line].self, from: d) { lines = l }
    }
    func save(_ key: String) { if let d = try? JSONEncoder().encode(lines) { UserDefaults.standard.set(d, forKey: key) } }

    mutating func note(_ m: MediaMatch, on: Bool, date: Date = Date()) {
        lines[m.id] = Line(date: date, came: Date(), removed: on ? nil : m)
        guard lines.count > 3000 else { return }
        for (k, _) in lines.filter({ $0.value.removed != nil }).sorted(by: { $0.value.date < $1.value.date }).prefix(500) { lines[k] = nil }
    }
    /// Is this newer than what is known here? `known`: the date of something written before there was a ledger.
    func takes(_ m: MediaMatch, on: Bool, date: Date, known: Date?) -> Bool {
        guard date < Date().addingTimeInterval(86400) else { return false }
        guard let old = lines[m.id]?.date ?? known else { return true }
        return date > old || (date == old && on && lines[m.id]?.removed != nil)
    }
    func removed(since d: Date) -> [(match: MediaMatch, date: Date)] {
        lines.values.compactMap { l in l.came > d ? l.removed.map { (match: $0, date: l.date) } : nil }
    }
}

/// Titles you keep at hand in the search sheet, in your own order.
@MainActor
final class Favorites: ObservableObject {
    static let shared = Favorites()
    @Published private(set) var items: [MediaMatch] = []
    private let key = "favoriteTitles"
    private(set) var ledger = Ledger("favoriteChanges")
    private static let old = Date(timeIntervalSince1970: 1)         // chosen before changes had dates

    init() {
        if let d = UserDefaults.standard.data(forKey: key), let list = try? JSONDecoder().decode([MediaMatch].self, from: d) {
            items = list
        }
    }

    func contains(_ m: MediaMatch) -> Bool { items.contains { $0.id == m.id } }

    func toggle(_ m: MediaMatch) {
        let on = !contains(m)
        if on { items.append(m) } else { items.removeAll { $0.id == m.id } }
        ledger.note(m, on: on)
        save()
    }

    func move(from: IndexSet, to: Int) {
        var list = items
        let moved = from.sorted().map { list[$0] }
        let target = to - from.filter { $0 < to }.count
        for i in from.sorted(by: >) { list.remove(at: i) }
        list.insert(contentsOf: moved, at: target)
        items = list
        save()
    }

    /// Puts one title where another one is; the rest make room.
    func put(_ id: String, at target: String) {
        guard id != target, let from = items.firstIndex(where: { $0.id == id }),
              let to = items.firstIndex(where: { $0.id == target }) else { return }
        items.insert(items.remove(at: from), at: to)
        save()
    }

    func remove(at offsets: IndexSet) {
        for i in offsets.sorted(by: >) { ledger.note(items.remove(at: i), on: false) }
        save()
    }

    // MARK: the other devices

    func since(_ d: Date) -> [(match: MediaMatch, on: Bool, date: Date)] {
        items.compactMap { m in
            let l = ledger.lines[m.id]
            return (l?.came ?? Self.old) > d ? (match: m, on: true, date: l?.date ?? Self.old) : nil
        } + ledger.removed(since: d).map { (match: $0.match, on: false, date: $0.date) }
    }
    func merge(_ m: MediaMatch, on: Bool, date: Date) {
        guard ledger.takes(m, on: on, date: date, known: contains(m) ? Self.old : nil) else { return }
        ledger.note(m, on: on, date: date)
        if on { if !contains(m) { items.append(m) } } else { items.removeAll { $0.id == m.id } }
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
        ledger.save("favoriteChanges")
    }
}
