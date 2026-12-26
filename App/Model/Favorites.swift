import Foundation

/// Titles you keep at hand in the search sheet, in your own order.
@MainActor
final class Favorites: ObservableObject {
    static let shared = Favorites()
    @Published private(set) var items: [MediaMatch] = []
    private let key = "favoriteTitles"

    init() {
        if let d = UserDefaults.standard.data(forKey: key), let list = try? JSONDecoder().decode([MediaMatch].self, from: d) {
            items = list
        }
    }

    func contains(_ m: MediaMatch) -> Bool { items.contains { $0.id == m.id } }

    func toggle(_ m: MediaMatch) {
        if contains(m) { items.removeAll { $0.id == m.id } } else { items.append(m) }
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
        for i in offsets.sorted(by: >) { items.remove(at: i) }
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}
