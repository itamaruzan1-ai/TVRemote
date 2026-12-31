import UIKit

/// The way to TMDB, for lists and for pictures. It has two doors, and the second is tried when the first is slow to answer.
/// The lines are made anew when the app comes back: those from before are often dead, and everything would wait for them in vain.
final class Net: @unchecked Sendable {
    static let shared = Net()
    private let lock = NSLock()
    private var line = Net.make()
    private var left: Date?
    private var second: [String: Int] = [:]             // how the second door did lately

    private static let doors = ["image.tmdb.org": "media.themoviedb.org", "api.themoviedb.org": "api.tmdb.org"]

    private static func make() -> URLSession {
        let c = URLSessionConfiguration.default
        c.urlCache = nil
        c.timeoutIntervalForRequest = 9
        c.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: c)
    }

    init() {
        let n = NotificationCenter.default
        n.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in self?.lock.withLock { self?.left = Date() } }
        n.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { [weak self] _ in self?.back() }
    }
    private func back() {
        let old: URLSession? = lock.withLock {
            guard let l = left, Date().timeIntervalSince(l) > 15 else { return nil }
            left = nil
            defer { line = Self.make() }
            return line
        }
        old?.invalidateAndCancel()              // whoever waited there asks again
        if old != nil { URLSession.shared.flush {} }
    }

    /// What came and its code; nil: no answer from either.
    func get(_ r: URLRequest) async -> (data: Data, code: Int)? {
        guard let u = r.url, let host = u.host(), let other = Self.doors[host], var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return await one(r) }
        c.host = other
        guard let there = c.url else { return await one(r) }
        var r2 = r
        r2.url = there
        let turned = lock.withLock { (second[host] ?? 0) >= 3 }
        let first = turned ? r2 : r, then = turned ? r : r2
        let answer: (data: Data, code: Int, late: Bool)? = await withTaskGroup(of: (data: Data, code: Int, late: Bool)?.self) { g in
            g.addTask { await self.one(first).map { ($0.data, $0.code, false) } }
            g.addTask {
                try? await Task.sleep(nanoseconds: 900_000_000)
                if Task.isCancelled { return nil }
                return await self.one(then).map { ($0.data, $0.code, true) }
            }
            var last: (data: Data, code: Int, late: Bool)?
            while let a = await g.next() {
                guard let a else { continue }
                last = a
                // "Not found" is an answer too. A door that is shut or tired is not.
                if a.code == 200 || a.code == 404 { g.cancelAll(); break }
            }
            return last
        }
        if let a = answer, a.code == 200 {
            lock.withLock { second[host] = max(-3, min(5, (second[host] ?? 0) + (a.late != turned ? 1 : -1))) }
        }
        return answer.map { ($0.data, $0.code) }
    }
    private func one(_ r: URLRequest) async -> (data: Data, code: Int)? {
        let s = lock.withLock { line }
        guard let (d, a) = try? await s.data(for: r) else { return nil }
        return (d, (a as? HTTPURLResponse)?.statusCode ?? 200)
    }
}

/// Only a few pictures come at once. The one that was asked for last is mostly the one that is looked at now, so it goes first;
/// what is fetched ahead of time waits until nobody looks at an empty place.
final class PictureGate: @unchecked Sendable {
    private let lock = NSLock()
    private var running = 0
    private var seen: [(URL, CheckedContinuation<Void, Never>)] = [], later: [(URL, CheckedContinuation<Void, Never>)] = []
    private let most = 8, mostAhead = 3

    func enter(_ u: URL, ahead: Bool) async {
        await withCheckedContinuation { k in
            let go = lock.withLock { () -> Bool in
                if running < (ahead ? mostAhead : most), !ahead || seen.isEmpty { running += 1; return true }
                if ahead { later.append((u, k)) } else { seen.append((u, k)) }
                return false
            }
            if go { k.resume() }
        }
    }
    func leave() {
        let next = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            running -= 1
            if let s = seen.popLast() { running += 1; return s.1 }
            if running < mostAhead, !later.isEmpty { running += 1; return later.removeFirst().1 }
            return nil
        }
        next?.resume()
    }
    /// Someone looks at it already.
    func hurry(_ u: URL) {
        let now = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            guard let i = later.firstIndex(where: { $0.0 == u }) else { return nil }
            let l = later.remove(at: i)
            if running < most { running += 1; return l.1 }
            seen.append(l)
            return nil
        }
        now?.resume()
    }
}
