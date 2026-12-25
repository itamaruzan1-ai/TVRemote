import Foundation
import Network
import UIKit

struct DeviceInfo: Equatable {
    var model = ""
    var android = ""
    var ramTotalMB = 0
    var ramAvailMB = 0
    var storageTotalMB = 0
    var storageFreeMB = 0
    var uptime: TimeInterval = 0
    var tempC: Double?

    var ramUsedFraction: Double { ramTotalMB > 0 ? 1 - Double(ramAvailMB) / Double(ramTotalMB) : 0 }
    var storageUsedFraction: Double { storageTotalMB > 0 ? 1 - Double(storageFreeMB) / Double(storageTotalMB) : 0 }
}

/// Streamer housekeeping over ADB: clean cache/RAM, restart, status, tweaks.
@MainActor
final class Maintenance: ObservableObject {
    static let shared = Maintenance()

    @Published private(set) var info: DeviceInfo?
    @Published private(set) var busy = false
    @Published var lastResult: String?
    @Published private(set) var recording = false
    @Published private(set) var recordStart: Date?
    @Published private(set) var fetchingVideo = false
    @Published var recordedVideo: URL?

    private var store: Store { Store.shared }
    private var host: String? { store.defaultDevice?.host }

    func refreshInfo() async {
        guard let host else { return }
        let cmd = """
        echo M=$(getprop ro.product.model); echo A=$(getprop ro.build.version.release); \
        grep -E 'MemTotal|MemAvailable' /proc/meminfo; df -k /data | tail -1 | sed 's/^/D /'; \
        echo U=$(cut -d' ' -f1 /proc/uptime); echo T=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null)
        """
        guard let out = await ADB.shared.shell(cmd, host: host) else { return }
        var i = DeviceInfo()
        for raw in out.split(separator: "\n") {
            let l = raw.trimmingCharacters(in: .whitespaces)
            let parts = l.split(whereSeparator: { $0 == " " }).map(String.init)
            if l.hasPrefix("M=") { i.model = String(l.dropFirst(2)) }
            else if l.hasPrefix("A=") { i.android = String(l.dropFirst(2)) }
            else if l.hasPrefix("MemTotal:"), parts.count > 1 { i.ramTotalMB = (Int(parts[1]) ?? 0) / 1024 }
            else if l.hasPrefix("MemAvailable:"), parts.count > 1 { i.ramAvailMB = (Int(parts[1]) ?? 0) / 1024 }
            else if l.hasPrefix("D "), parts.count >= 5 {
                // D <fs> <total> <used> <available> ...
                i.storageTotalMB = (Int(parts[2]) ?? 0) / 1024
                i.storageFreeMB = (Int(parts[4]) ?? 0) / 1024
            }
            else if l.hasPrefix("U=") { i.uptime = Double(l.dropFirst(2)) ?? 0 }
            else if l.hasPrefix("T="), let t = Double(l.dropFirst(2)) { i.tempC = t > 1000 ? t / 1000 : t }
        }
        info = i
    }

    /// Clears app caches and closes background apps (the app on screen keeps running).
    func clean(silent: Bool = false) async {
        guard let host, !busy else { return }
        busy = true
        defer { busy = false }
        await refreshInfo()
        let before = info?.ramAvailMB ?? 0
        let beforeDisk = info?.storageFreeMB ?? 0
        _ = await ADB.shared.shell("pm trim-caches 999G; am kill-all; sync; echo ok", host: host, timeout: 40)
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        await refreshInfo()
        let ram = max(0, (info?.ramAvailMB ?? 0) - before)
        let disk = max(0, (info?.storageFreeMB ?? 0) - beforeDisk)
        store.lastAutoClean = Date()
        if !silent || ram > 0 {
            lastResult = "שוחררו \(ram) MB זיכרון ו-\(disk) MB אחסון"
            if !silent { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        }
    }

    // MARK: turning on from the phone

    @Published var wakeReport: String?
    @Published var wakeTesting = false

    /// Turns the streamer off. With "turn on from the iPhone" a small helper first keeps its
    /// network awake; it runs only while the streamer is off.
    func powerOff() async {
        if store.keepNetwork, store.useADB, let host { _ = await ADB.shared.startHold(host: host) }
        RemoteSession.shared.press(.power)
    }

    func powerToggle() async {
        if RemoteSession.shared.isOn { await powerOff() } else { _ = await RemoteSession.shared.wake() }
    }

    /// The streamer is on again – the helper is not needed.
    func releaseHold() {
        guard store.keepNetwork, store.useADB, let host else { return }
        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)   // let the TV report its real state first
            let r = RemoteSession.shared
            guard r.isConnected, r.isOn, !wakeTesting, await ADB.shared.isAwake(host: host) else { return }
            await ADB.shared.stopHold(host: host)
        }
    }

    /// Checks that the streamer lets the helper keep it awake.
    func setKeepNetwork(_ on: Bool) async -> Bool {
        guard let host else { return false }
        let ok = on ? await ADB.shared.startHold(host: host) : true
        await ADB.shared.stopHold(host: host)
        return ok
    }

    /// Turns the TV off, watches for a minute whether it stays on the network, and turns it on again.
    func testWake() async {
        guard let host, !wakeTesting else { return }
        wakeTesting = true
        defer { wakeTesting = false }
        wakeReport = "מכבה את הסטרימר…"
        let facts = await ADB.shared.shell("echo Android $(getprop ro.build.version.release) $(getprop ro.product.model)", host: host) ?? "ADB לא ענה"
        let held = store.keepNetwork ? await ADB.shared.startHold(host: host) : false
        let remote = RemoteSession.shared
        remote.press(.power)
        let start = Date()
        var lost: Int?
        while Date().timeIntervalSince(start) < 60 {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            let t = Int(Date().timeIntervalSince(start))
            wakeReport = "כבוי \(t) שניות מתוך 60…"
            if await PortProbe.isOpen(host, 5555) { lost = nil } else if lost == nil { lost = t }
        }
        wakeReport = "מנסה להדליק…"
        var ok = await remote.wake()
        if ok { ok = await ADB.shared.isAwake(host: host) }     // ask Android itself, not the remote
        wakeReport = [
            ok ? "✓ הסטרימר נדלק מהאייפון" : "✗ הסטרימר לא נדלק מהאייפון",
            lost.map { "התנתק מהרשת אחרי כ-\($0) שנ׳" } ?? "נשאר ברשת כל הדקה",
            facts.trimmingCharacters(in: .whitespacesAndNewlines),
            "נעילה: \(store.keepNetwork ? (held ? "פעילה" : "נכשלה") : "כבויה")",
        ].joined(separator: "\n")
        if ok { await ADB.shared.stopHold(host: host) }
    }

    func reboot() async {
        guard let host else { return }
        lastResult = "הסטרימר מופעל מחדש…"
        await ADB.shared.reboot(host: host)
    }

    private let recPath = "/sdcard/tvremote_rec.mp4"

    /// Records the TV screen (max 3 minutes) until stopRecording().
    func startRecording() {
        guard let host, !recording else { return }
        recording = true
        recordStart = Date()
        lastResult = nil
        Task {
            _ = await ADB.shared.service("shell:screenrecord --bit-rate 8000000 --time-limit 180 \(recPath)",
                                         host: host, timeout: 200)
            recording = false
            recordStart = nil
            fetchingVideo = true
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let data = await ADB.shared.service("exec:cat \(recPath)", host: host, timeout: 180)
            _ = await ADB.shared.shell("rm -f \(recPath)", host: host)
            fetchingVideo = false
            if let data, data.count > 1000 {
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("TV-\(Int(Date().timeIntervalSince1970)).mp4")
                try? data.write(to: url)
                recordedVideo = url
            } else {
                lastResult = "ההקלטה נכשלה (תוכן מוגן, כמו נטפליקס, לא ניתן להקליט)"
            }
        }
    }

    func stopRecording() {
        guard let host, recording else { return }
        Task { _ = await ADB.shared.shell("pkill -2 screenrecord || kill -2 $(pidof screenrecord)", host: host) }
    }

    func screenshot() async -> UIImage? {
        guard let host, let d = await ADB.shared.screenshot(host: host) else { return nil }
        return UIImage(data: d)
    }

    /// Animations at 0.5x feel snappier on a weak box; off restores the defaults.
    func applyAnimations(fast: Bool) async {
        guard let host else { return }
        let v = fast ? "0.5" : "1.0"
        _ = await ADB.shared.shell("settings put global window_animation_scale \(v); settings put global transition_animation_scale \(v); settings put global animator_duration_scale \(v)", host: host)
    }

    /// Called when the remote connects: cleans automatically if it's due.
    func autoCleanIfDue() {
        guard store.useADB, store.autoClean else { return }
        let due = store.lastAutoClean.map { Date().timeIntervalSince($0) > Double(store.autoCleanHours) * 3600 } ?? true
        guard due else { return }
        Task { await clean(silent: true) }
    }
}

/// Is a TCP port answering?
enum PortProbe {
    static func isOpen(_ host: String, _ port: UInt16) async -> Bool {
        let queue = DispatchQueue(label: "probe")
        let c = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        return await withCheckedContinuation { cont in
            var done = false
            func finish(_ ok: Bool) {
                guard !done else { return }
                done = true
                c.stateUpdateHandler = nil
                c.cancel()
                cont.resume(returning: ok)
            }
            c.stateUpdateHandler = { st in
                switch st {
                case .ready: finish(true)
                case .failed, .waiting: finish(false)
                default: break
                }
            }
            c.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 3) { finish(false) }
        }
    }
}
