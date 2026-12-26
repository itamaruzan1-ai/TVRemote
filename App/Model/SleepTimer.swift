import Foundation

/// Turns the streamer off later. The streamer itself counts, so it works even when the phone is off or away.
@MainActor
final class SleepTimer: ObservableObject {
    static let shared = SleepTimer()

    enum Mode: Equatable { case minutes(Int), end }

    @Published private(set) var mode: Mode? { didSet { save() } }
    @Published private(set) var at: Date? { didSet { save() } }          // when it turns off
    @Published private(set) var failed = false

    private static let file = "/data/local/tmp/tvremote_sleep"
    private var moving = false
    private let key = "sleepTimer"

    /// The streamer goes on counting when the app is closed, so the app has to remember that too.
    init() {
        guard let v = UserDefaults.standard.array(forKey: key) as? [Double], v.count == 2, v[1] > Date().timeIntervalSince1970 else { return }
        mode = v[0] > 0 ? .minutes(Int(v[0])) : .end
        at = Date(timeIntervalSince1970: v[1])
    }

    private func save() {
        guard let mode, let at else { UserDefaults.standard.removeObject(forKey: key); return }
        var n = 0
        if case .minutes(let m) = mode { n = m }
        UserDefaults.standard.set([Double(n), at.timeIntervalSince1970], forKey: key)
    }

    /// "23:40", or "at the end" while a pause makes the time unknown.
    var label: String? {
        guard let at else { return nil }
        if mode == .end && !NowPlaying.shared.isPlaying { return "בסוף" }
        return at.formatted(date: .omitted, time: .shortened)
    }

    func set(_ m: Mode) async {
        failed = false
        switch m {
        case .minutes(let n):
            if await arm(seconds: n * 60) { mode = m }
        case .end:
            guard let left = Self.left else { failed = true; return }
            if await arm(seconds: left) { mode = m }
        }
    }

    func cancel() async {
        mode = nil
        at = nil
        guard let host = Store.shared.defaultDevice?.host else { return }
        _ = await ADB.shared.shell("rm -f \(Self.file); echo ok", host: host)
    }

    /// Seconds to the end of what plays, a moment before the next episode would begin.
    private static var left: Int? {
        guard let p = NowPlaying.shared.playback, p.duration > 0 else { return nil }
        return max(5, Int(p.duration - p.current) - 3)
    }

    /// Called with every look at the TV: "at the end" moves along with pauses, jumps and a change of episode.
    func follow() {
        if let at, Date() > at.addingTimeInterval(20) { mode = nil; self.at = nil }
        guard mode == .end, !moving, let at, let left = Self.left else { return }
        if NowPlaying.shared.isPlaying {
            guard abs(at.timeIntervalSinceNow - Double(left)) > 8 else { return }
        } else {
            // Paused: keep it well away until the movie goes on.
            guard at.timeIntervalSinceNow < Double(left) + 60 else { return }
        }
        moving = true
        Task {
            _ = await arm(seconds: NowPlaying.shared.isPlaying ? left : left + 1800)
            moving = false
        }
    }

    /// The streamer gets a note with a number. When the time comes it goes to sleep only if the note still holds
    /// that number (nobody cancelled or moved it) and only if it is really that time (it wasn't asleep meanwhile).
    private func arm(seconds: Int) async -> Bool {
        guard let host = Store.shared.defaultDevice?.host else { failed = true; return false }
        let out = await ADB.shared.shell(Self.command(seconds: seconds, token: Int.random(in: 100_000...999_999)), host: host)
        guard out?.contains("armed") == true else { failed = true; return false }
        at = Date().addingTimeInterval(Double(seconds))
        return true
    }

    nonisolated static func command(seconds n: Int, token: Int) -> String {
        "T=$(( $(date +%s) + \(n) + 90 )); echo \(token) > \(file); "
            + "setsid sh -c \"sleep \(n); [ \\\"\\$(cat \(file) 2>/dev/null)\\\" = \(token) ] && [ \\$(date +%s) -lt $T ] && "
            + "{ rm -f \(file); input keyevent 127; sleep 2; input keyevent 223; }\" >/dev/null 2>&1 </dev/null & echo armed"
    }
}
