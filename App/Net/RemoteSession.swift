import Foundation
import UIKit
import Network

enum Key: Int {
    case home = 3, back = 4
    case up = 19, down = 20, left = 21, right = 22, center = 23
    case volUp = 24, volDown = 25, power = 26
    case enter = 66, del = 67, menu = 82, search = 84
    case playPause = 85, play = 126, pause = 127, next = 87, previous = 88, rewind = 89, fastForward = 90
    case mute = 164, info = 165, captions = 175, settings = 176, assist = 219, wakeup = 224
}

enum Direction: Int { case startLong = 1, endLong = 2, short = 3 }

/// Talks to the TV on port 6466 (Android TV Remote v2).
final class RemoteSession: ObservableObject {
    static let shared = RemoteSession()
    enum Status: Equatable {
        case noDevice
        case connecting
        case connected
        case needsPairing
        case offline(String)
    }

    @Published private(set) var status: Status = .noDevice
    @Published private(set) var device: TVDevice?
    @Published private(set) var currentApp: String?
    @Published private(set) var isOn = true
    @Published private(set) var volume: (level: Int, max: Int, muted: Bool)?

    private let queue = DispatchQueue(label: "remote")
    private var link: FramedTLS?
    private var gotConfigure = false
    private var failures = 0
    private var retryWork: DispatchWorkItem?
    /// Changes every time the TV opens its on-screen keyboard.
    @Published private(set) var keyboardRequest = 0
    private var lastKeyboardSignal = Date.distantPast
    private var imeCounter = 0
    private var hasImeCounter = false
    private var hasFieldCounter = false
    private var fieldCounter = 0
    private var generation = 0

    var isConnected: Bool { status == .connected }

    // MARK: a short break in the line

    /// The line was fine a moment ago and is being renewed: the screen stays as it was, and what is
    /// pressed meanwhile goes out as soon as the TV answers. Only a longer silence is shown.
    @Published private(set) var isRenewing = false
    var looksConnected: Bool { isConnected || isRenewing }
    private static let patience = 3.0
    private var renewal = 0
    private var held: [(inout PB) -> Void] = []
    private var away: UIBackgroundTaskIdentifier = .invalid
    private var leaving: DispatchWorkItem?

    private func beginRenewing() {
        isRenewing = true
        renewal += 1
        let mine = renewal
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak self] in
            // Nobody is looking while the app is away; the count starts again on the way back.
            guard let self, mine == self.renewal, UIApplication.shared.applicationState == .active else { return }
            self.endRenewing()
        }
    }

    private func endRenewing() {
        renewal += 1
        held = []
        if isRenewing { isRenewing = false }
    }

    /// Pulling down the notifications or a glance at another app also counts as leaving:
    /// the line is kept for a while, so that coming right back finds it as it was.
    func leave() {
        stay()
        guard isConnected else { suspend(); return }
        away = UIApplication.shared.beginBackgroundTask(withName: "line") { [weak self] in self?.suspendNow() }
        guard away != .invalid else { suspend(); return }
        let w = DispatchWorkItem { [weak self] in self?.suspendNow() }
        leaving = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: w)
    }

    private func suspendNow() {
        suspend()
        stay()
    }

    private func stay() {
        leaving?.cancel()
        leaving = nil
        if away != .invalid {
            UIApplication.shared.endBackgroundTask(away)
            away = .invalid
        }
    }

    // MARK: waking

    @Published private(set) var isWaking = false
    private var knocker: FramedTLS?

    /// In standby newer Android TVs close the remote port and listen only on 6465.
    /// Connecting there brings the remote service back.
    func knock() {
        guard let host = device?.host, let identity = CertUtil.identity else { return }
        knocker?.cancel()
        let k = FramedTLS(host: host, port: 6465, identity: identity, queue: queue)
        knocker = k
        k.start()
    }

    /// What the TV itself said about being on, on the current connection.
    private var powerReport: Bool?

    /// A TV that fell asleep leaves a dead connection behind – ask the port, not the status.
    @MainActor
    func isReachable() async -> Bool {
        for _ in 0..<16 where isRenewing && !isConnected { try? await Task.sleep(nanoseconds: 200_000_000) }
        guard isConnected, let host = device?.host else { return false }
        return await PortProbe.isOpen(host, 6466)
    }

    /// Turns a sleeping TV on. True only when the TV reports that it is on.
    @MainActor
    func wake() async -> Bool {
        guard !isWaking else { return true }
        isWaking = true
        defer { isWaking = false; knocker?.cancel(); knocker = nil }
        let target = device ?? Store.shared.defaultDevice
        if isConnected, !(await isReachable()) { connect(to: target) }
        for i in 0..<5 {
            if isConnected { break }
            if i % 3 == 0 { knock() }
            if status != .connecting { connect(to: target) }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
        guard isConnected else { return false }
        for key in [nil, Key.wakeup, Key.power] {
            if let key { press(key) }
            for _ in 0..<6 {
                if powerReport == true { return true }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        return powerReport == true
    }

    // MARK: lifecycle

    func connect(to dev: TVDevice?) {
        retryWork?.cancel()
        disconnectLink()
        if dev?.host != device?.host || dev?.paired != true { endRenewing() }
        device = dev
        guard let dev else { status = .noDevice; return }
        guard dev.paired else { status = .needsPairing; return }
        guard let identity = CertUtil.identity else { status = .offline("חסרה תעודה"); return }

        status = .connecting
        gotConfigure = false
        powerReport = nil
        fieldText = nil
        generation += 1
        let gen = generation
        let l = FramedTLS(host: dev.host, port: 6466, identity: identity, queue: queue)
        link = l
        l.onEvent = { [weak self] ev in
            guard let self else { return }
            switch ev {
            case .ready:
                break
            case .message(let d):
                self.handle(d)
            case .closed(let err):
                DispatchQueue.main.async {
                    guard gen == self.generation else { return }
                    self.linkClosed(err)
                }
            }
        }
        l.start()
        // The TV may accept the call and then say nothing (its Wi-Fi just dropped): don't wait forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, gen == self.generation, self.status == .connecting else { return }
            self.disconnectLink()
            self.linkClosed(nil)
        }
    }

    /// Reconnect if we are not connected (e.g. when coming back to the app).
    func ensureConnected() {
        stay()
        if isRenewing, !isConnected { beginRenewing() }
        switch status {
        case .connected, .connecting: return
        default: connect(to: Store.shared.defaultDevice)
        }
    }

    func suspend() {
        retryWork?.cancel()
        if isConnected { isRenewing = true; renewal += 1 }
        disconnectLink()
        if device != nil, status != .needsPairing { status = .offline("") }
    }

    private func disconnectLink() {
        generation += 1
        link?.onEvent = nil
        link?.cancel()
        link = nil
    }

    private func linkClosed(_ err: Error?) {
        link = nil
        let hadSession = gotConfigure
        if hadSession {
            failures = 0
        } else {
            failures += 1
            AddressBook.shared.look()
        }
        // Never got a session and the TLS handshake keeps failing → TV forgot us.
        if !hadSession, failures >= 3, let ne = err as? NWError, Self.looksLikeAuthFailure(ne) {
            status = .needsPairing
            endRenewing()
            return
        }
        if hadSession { beginRenewing() }
        status = .offline(hadSession ? "החיבור נותק" : "הטלוויזיה לא עונה")
        let delay = hadSession ? 0.15 : min(8.0, 0.6 * Double(max(1, failures)))
        let w = DispatchWorkItem { [weak self] in
            guard let self, UIApplication.shared.applicationState == .active || AudioKeeper.shared.wantsKeepAlive else { return }
            self.connect(to: self.device)
        }
        retryWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    private static func looksLikeAuthFailure(_ e: NWError) -> Bool {
        switch e {
        case .tls: return true
        case .posix(let code): return code == .ECONNRESET || code == .ECONNABORTED
        default: return false
        }
    }

    // MARK: incoming

    private func handle(_ d: Data) {
        guard let m = PBMessage(d) else { return }

        if m.has(1) {               // remote_configure
            send { $0.msg(1) { c in
                c.int(1, 622)
                c.msg(2) { i in
                    i.string(1, "iPhone")
                    i.string(2, "Apple")
                    i.int(3, 1)
                    i.string(4, "1")
                    i.string(5, "atvremote")
                    i.string(6, "1.0.0")
                }
            } }
        }
        if m.has(2) {               // remote_set_active
            send { $0.msg(2) { a in a.int(1, 622) } }
            DispatchQueue.main.async {
                self.gotConfigure = true
                self.failures = 0
                self.status = .connected
                AddressBook.shared.offer = nil
                let waiting = self.held
                self.endRenewing()
                waiting.forEach { self.send($0) }
            }
        }
        if let ping = m.msg(8) {    // ping → pong
            let v = ping.int(1) ?? 0
            send { $0.msg(9) { p in p.int(1, v) } }
        }
        if let start = m.msg(40) {
            let on = (start.int(1) ?? 0) != 0
            DispatchQueue.main.async { self.isOn = on; self.powerReport = on }
        }
        if let ime = m.msg(20), let pkg = ime.msg(1)?.string(12), !pkg.isEmpty {
            DispatchQueue.main.async { self.currentApp = pkg }
        }
        // IME counters – the TV only accepts text with the current counters.
        if let inject = m.msg(20) {
            if let c = inject.msg(1)?.int(1), c != 0 { imeCounter = c; hasImeCounter = true }
            if let f = inject.msg(2)?.int(1), f != 0 { fieldCounter = f; hasFieldCounter = true }
            if let field = inject.msg(2) { setField(field.string(2) ?? "") }
        }
        if let show = m.msg(22), let status = show.msg(2) {
            if let f = status.int(1) { fieldCounter = f; hasFieldCounter = true }
            setField(status.string(2) ?? "")
        }
        if let edit = m.msg(21) {
            if !hasImeCounter, let c = edit.int(1) { imeCounter = c }
            if !hasFieldCounter, let f = edit.int(2) { fieldCounter = f }
            if (edit.int(1) ?? 0) == 0 { setField(nil) }        // the TV closed its keyboard
        }

        // The TV shows its keyboard (a text field got focus).
        if m.msg(22)?.has(2) == true || (m.msg(20)?.has(2) ?? false) {
            DispatchQueue.main.async {
                if Date().timeIntervalSince(self.lastKeyboardSignal) > 2 {
                    self.lastKeyboardSignal = Date()
                    self.keyboardRequest += 1
                }
            }
        }
        if let vol = m.msg(50) {
            let v = (level: vol.int(7) ?? 0, max: vol.int(6) ?? 100, muted: (vol.int(8) ?? 0) != 0)
            DispatchQueue.main.async { self.volume = v }
        }
    }

    /// The text in the TV's focused field, as the TV reports it (nil: no field open).
    @Published private(set) var fieldText: String?

    private func setField(_ text: String?) {
        DispatchQueue.main.async { if self.fieldText != text { self.fieldText = text } }
    }

    // MARK: outgoing

    private func send(_ build: @escaping (inout PB) -> Void) {
        queue.async { [weak self] in
            self?.link?.send(PB.make(build))
        }
    }

    /// Keys and links pressed while the line is being renewed wait for it.
    private func sendOrHold(_ build: @escaping (inout PB) -> Void) {
        if isRenewing, !isConnected {
            if held.count < 24 { held.append(build) }
        } else {
            send(build)
        }
    }

    private(set) var lastKeyAt = Date.distantPast
    private(set) var lastExitAt = Date.distantPast         // back or home

    func press(_ key: Key, _ dir: Direction = .short) {
        lastKeyAt = Date()
        if key == .back || key == .home { lastExitAt = Date() }
        sendOrHold { $0.msg(10) { k in
            k.int(1, key.rawValue)
            k.int(2, dir.rawValue)
        } }
    }

    func launch(_ link: String) {
        sendOrHold { $0.msg(90) { a in a.string(1, link) } }
    }

    /// Empties the text field on the TV (whatever was typed there before).
    func clearText() {
        queue.async { [weak self] in
            guard let self else { return }
            let ime = self.imeCounter, field = self.fieldCounter
            self.link?.send(PB.make { $0.msg(21) { b in
                b.int(1, ime)
                b.int(2, field)
                b.msg(3) { e in
                    e.int(1, 1)
                    e.msg(2) { o in
                        o.int(1, 0)
                        o.int(2, 0)
                        o.string(3, "")
                    }
                }
            } })
        }
        // Backup: a burst of Delete presses (harmless on an empty field).
        for i in 0..<40 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15 + Double(i) * 0.025) { self.press(.del) }
        }
    }

    func sendText(_ text: String) {
        guard !text.isEmpty else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let n = text.utf16.count
            let ime = self.imeCounter, field = self.fieldCounter
            self.link?.send(PB.make { $0.msg(21) { b in
                b.int(1, ime)
                b.int(2, field)
                b.msg(3) { e in
                    e.int(1, 1)
                    e.msg(2) { o in
                        o.int(1, n)
                        o.int(2, n)
                        o.string(3, text)
                    }
                }
            } })
        }
    }
}

extension RemoteSession {
    /// Opens a quick-access app: deep links go through the remote protocol;
    /// package names go through ADB when it is on (works for apps installed
    /// outside Google Play), otherwise through the Play Store launcher.
    func open(_ s: AppShortcut) {
        let l = s.link.trimmingCharacters(in: .whitespacesAndNewlines)
        if l.contains("://") || l.hasPrefix("intent:") {
            launch(l)
            return
        }
        let store = Store.shared
        if store.useADB, let host = device?.host ?? store.defaultDevice?.host, let pkg = s.effectivePackage {
            Task {
                let ok = await ADB.shared.launch(package: pkg, host: host)
                if !ok { DispatchQueue.main.async { self.launch(s.launchLink) } }
            }
        } else {
            launch(s.launchLink)
        }
    }
}

/// Mirrors the phone's text box to the TV while typing. The TV only inserts at the cursor,
/// so every change becomes Deletes for the end that changed plus an insert of the new end,
/// one step at a time – each one waits until the TV reports the result.
@MainActor
final class LiveTyping {
    private let remote: RemoteSession
    private var target = ""
    private var sent = ""
    private var running = false
    private var blind = false           // the TV doesn't report the text (e.g. passwords)

    init(remote: RemoteSession) {
        self.remote = remote
        sent = remote.fieldText ?? ""
        target = sent
    }

    func type(_ text: String) {
        target = text
        guard !running else { return }
        running = true
        Task {
            await run()
            running = false
        }
    }

    /// Finishes sending and presses the TV keyboard's Enter.
    func submit() {
        Task {
            for _ in 0..<40 where running { try? await Task.sleep(nanoseconds: 50_000_000) }
            remote.press(.enter)
        }
    }

    private func run() async {
        var failures = 0
        while true {
            let goal = target
            let old = blind ? sent : (remote.fieldText ?? sent)
            if old == goal { sent = goal; return }
            let common = old.commonPrefix(with: goal)
            let deletes = old.count - common.count
            for _ in 0..<deletes {
                remote.press(.del)
                try? await Task.sleep(nanoseconds: 15_000_000)
            }
            if deletes > 0 { await wait(for: common) }
            let tail = String(goal.dropFirst(common.count))
            if !tail.isEmpty { remote.sendText(tail) }
            sent = goal
            if await wait(for: goal) { failures = 0 } else {
                failures += 1
                if failures >= 2 { blind = true }
                if blind && target == goal { return }
            }
        }
    }

    @discardableResult
    private func wait(for text: String) async -> Bool {
        for _ in 0..<(blind ? 4 : 30) {
            if remote.fieldText == text { return true }
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        return false
    }
}

extension RemoteSession {
    /// Where the TV really is. By itself it tells of a change only now and then, mostly when something can be typed there.
    /// So it is asked, where that is possible: what has the focus, and which app is its home.
    @MainActor
    func look() async {
        guard Store.shared.useADB, looksConnected, isOn, let host = device?.host ?? Store.shared.defaultDevice?.host else { return }
        let ask = "dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | head -3; echo HOME; cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME | tail -1"
        guard let out = await ADB.shared.shell(ask, host: host, timeout: 3) else { return }
        let parts = out.components(separatedBy: "HOME")
        func package(_ line: String) -> String? {
            line.range(of: #"[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+(?=/)"#, options: .regularExpression).map { String(line[$0]) }
        }
        if parts.count > 1, let home = package(parts[1]), home != "android" { AppLauncher.learn(home: home) }
        // A menu or a message over the app has no name of its own; then the app under it counts.
        let lines = parts[0].split(separator: "\n").map(String.init)
        let front = lines.filter { $0.contains("mCurrentFocus") }.compactMap(package).first ?? lines.filter { $0.contains("mFocusedApp") }.compactMap(package).first
        if let front, front != currentApp { currentApp = front }
    }
}

#if DEBUG
extension RemoteSession {
    func demo() {
        status = .connected
        currentApp = "com.nuvio.tv"
        volume = (6, 15, false)
    }
}
#endif
