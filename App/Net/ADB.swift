import Foundation
import UIKit
import Network
import Security

/// A small ADB (Android Debug Bridge) client over Wi-Fi (port 5555).
/// Used to launch apps that were installed outside Google Play, list installed
/// apps, and read what is playing (media session) on the streamer.
final class ADB: ObservableObject {
    static let shared = ADB()

    enum State: Equatable {
        case off
        case connecting
        case waitingApproval
        case ready
        case failed(String)
    }

    @Published private(set) var state: State = .off

    private let queue = DispatchQueue(label: "adb")
    private var conn: NWConnection?
    private var host: String?
    private var buffer = Data()
    private var sentSignature = false
    private var nextID: UInt32 = 1
    private var streams: [UInt32: Stream] = [:]
    private var readyWaiters: [(Bool) -> Void] = []

    private final class Stream {
        var output = Data()
        var remoteID: UInt32 = 0
        var done: ((Data?) -> Void)?
        init(done: @escaping (Data?) -> Void) { self.done = done }
    }

    // MARK: protocol constants
    private enum Cmd: UInt32 {
        case cnxn = 0x4e584e43, auth = 0x48545541, open = 0x4e45504f
        case okay = 0x59414b4f, clse = 0x45534c43, wrte = 0x45545257
    }

    private func setState(_ s: State) {
        DispatchQueue.main.async { self.state = s }
    }

    // MARK: connection

    /// Connects (if needed) and waits until the TV accepted us.
    func ensureReady(host h: String, timeout: Double = 30) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            queue.async {
                var resumed = false
                let finish: (Bool) -> Void = { ok in
                    if !resumed { resumed = true; cont.resume(returning: ok) }
                }
                if self.conn != nil, self.host == h, self.isReady {
                    finish(true); return
                }
                self.readyWaiters.append(finish)
                if self.conn == nil || self.host != h { self.open(h) }
                self.queue.asyncAfter(deadline: .now() + timeout) { finish(false) }
            }
        }
    }

    private var isReady = false

    private func open(_ h: String) {
        conn?.cancel()
        host = h
        buffer = Data()
        sentSignature = false
        isReady = false
        setState(.connecting)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 5
        tcp.enableKeepalive = true
        let c = NWConnection(host: NWEndpoint.Host(h), port: 5555, using: NWParameters(tls: nil, tcp: tcp))
        conn = c
        c.stateUpdateHandler = { [weak self, weak c] st in
            guard let self, let c, c === self.conn else { return }
            switch st {
            case .ready:
                self.send(.cnxn, 0x01000000, 256 * 1024, Data("host::\0".utf8))
                self.receive(c)
            case .failed(let e), .waiting(let e):
                self.fail("לא מצליח להתחבר ל-ADB (\(e.localizedDescription))")
            default: break
            }
        }
        c.start(queue: queue)
    }

    func disconnect() {
        queue.async {
            self.conn?.cancel()
            self.conn = nil
            self.isReady = false
            self.setState(.off)
        }
    }

    private func fail(_ msg: String) {
        conn?.cancel()
        conn = nil
        isReady = false
        setState(.failed(msg))
        let w = readyWaiters; readyWaiters = []
        w.forEach { $0(false) }
        let s = streams; streams = [:]
        s.values.forEach { $0.done?(nil); $0.done = nil }
    }

    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 512 * 1024) { [weak self] data, _, complete, err in
            guard let self, c === self.conn else { return }
            if let data { self.buffer.append(data); self.parse() }
            if err != nil || complete {
                self.fail("ה-ADB התנתק")
            } else {
                self.receive(c)
            }
        }
    }

    private func parse() {
        while buffer.count >= 24 {
            let b = [UInt8](buffer.prefix(24))
            func le(_ o: Int) -> UInt32 {
                UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24
            }
            let cmd = le(0), a0 = le(4), a1 = le(8), len = Int(le(12))
            guard buffer.count >= 24 + len else { return }
            let payload = Data(buffer.subdata(in: (buffer.startIndex + 24)..<(buffer.startIndex + 24 + len)))
            buffer = Data(buffer.dropFirst(24 + len))
            handle(cmd, a0, a1, payload)
        }
    }

    private func handle(_ cmd: UInt32, _ a0: UInt32, _ a1: UInt32, _ data: Data) {
        guard let c = Cmd(rawValue: cmd) else { return }
        switch c {
        case .auth where a0 == 1:
            if !sentSignature, let sig = ADBKey.sign(data) {
                sentSignature = true
                send(.auth, 2, 0, sig)
            } else {
                setState(.waitingApproval)
                send(.auth, 3, 0, ADBKey.publicKeyBlob())
            }
        case .cnxn:
            isReady = true
            setState(.ready)
            let w = readyWaiters; readyWaiters = []
            w.forEach { $0(true) }
        case .okay:
            streams[a1]?.remoteID = a0
        case .wrte:
            if let s = streams[a1] {
                s.output.append(data)
                send(.okay, a1, a0, Data())
            }
        case .clse:
            if let s = streams.removeValue(forKey: a1) {
                send(.clse, a1, a0, Data())
                s.done?(s.output)
                s.done = nil
            }
        default:
            break
        }
    }

    private func send(_ cmd: Cmd, _ a0: UInt32, _ a1: UInt32, _ data: Data) {
        var d = Data(capacity: 24 + data.count)
        func put(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        put(cmd.rawValue); put(a0); put(a1); put(UInt32(data.count))
        put(data.reduce(UInt32(0)) { $0 &+ UInt32($1) })
        put(cmd.rawValue ^ 0xffffffff)
        d.append(data)
        conn?.send(content: d, completion: .idempotent)
    }

    // MARK: shell

    /// Runs a shell command on the streamer and returns its output (nil on failure).
    func shell(_ command: String, host h: String, timeout: Double = 10) async -> String? {
        guard let d = await service("shell:\(command)", host: h, timeout: timeout) else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    /// Opens any ADB service ("shell:…", "exec:…", "reboot:") and collects its output.
    func service(_ dest: String, host h: String, timeout: Double = 10) async -> Data? {
        guard await ensureReady(host: h) else { return nil }
        return await withCheckedContinuation { (cont: CheckedContinuation<Data?, Never>) in
            queue.async {
                var resumed = false
                let id = self.nextID
                self.nextID &+= 1
                let s = Stream { out in
                    if !resumed { resumed = true; cont.resume(returning: out) }
                }
                self.streams[id] = s
                self.send(.open, id, 0, Data((dest + "\0").utf8))
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    if let s = self.streams.removeValue(forKey: id) {
                        s.done?(s.output)
                        s.done = nil
                    }
                }
            }
        }
    }

    /// PNG screenshot of the TV screen.
    func screenshot(host h: String) async -> Data? {
        guard let d = await service("exec:screencap -p", host: h, timeout: 15), d.count > 100 else { return nil }
        return d
    }

    private static var rawScreen = true

    /// The TV's screen as fast as possible, for looking at it again and again. Turning it into a PNG
    /// is slow work for the streamer; the raw picture, lightly packed, is not.
    func quickScreen(host h: String) async -> UIImage? {
        if Self.rawScreen {
            if let d = await service("exec:screencap | gzip -1", host: h, timeout: 10), let i = Self.image(raw: d) { return i }
            Self.rawScreen = false
        }
        return await screenshot(host: h).flatMap { UIImage(data: $0) }
    }

    /// A gzip of: width, height, format (and more, depending on the version), then four bytes a pixel.
    private static func image(raw zipped: Data) -> UIImage? {
        guard zipped.count > 40, zipped.prefix(4) == Data([0x1f, 0x8b, 8, 0]),
              let d = try? (Data(zipped.dropFirst(10).dropLast(8)) as NSData).decompressed(using: .zlib) as Data, d.count > 16 else { return nil }
        let b = [UInt8](d.prefix(8))
        let w = Int(b[0]) | Int(b[1]) << 8 | Int(b[2]) << 16, height = Int(b[4]) | Int(b[5]) << 8 | Int(b[6]) << 16
        let header = d.count - w * height * 4
        guard w > 100, height > 100, header >= 12, header <= 64,
              let provider = CGDataProvider(data: Data(d.dropFirst(header)) as CFData),
              let cg = CGImage(width: w, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Graceful restart (same path as the TV's own "Restart" menu: apps are told to
    /// shut down and save first). Falls back to the direct ADB reboot only if needed.
    func reboot(host h: String) async {
        let out = await shell("svc power reboot userrequested 2>&1; echo rc=$?", host: h, timeout: 6) ?? ""
        let failed = out.contains("Error") || out.contains("Exception") || out.contains("denied") || out.contains("not found")
        if failed {
            _ = await service("reboot:", host: h, timeout: 3)
        }
        disconnect()
    }

    // MARK: helpers

    func launch(package pkg: String, host h: String) async -> Bool {
        let safe = pkg.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" }
        guard !safe.isEmpty else { return false }
        let boost = Store.shared.boostBeforeLaunch ? "am kill-all; " : ""
        let cmd = boost + "monkey -p \(safe) -c android.intent.category.LEANBACK_LAUNCHER 1 2>&1 | grep -q 'No activities' && monkey -p \(safe) -c android.intent.category.LAUNCHER 1 2>&1; echo done"
        let out = await shell(cmd, host: h)
        return out != nil
    }

    /// Waits until a Play/Resume button is on screen (reads the UI via uiautomator).
    func waitForPlayButton(host h: String, timeout: Double) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let pattern = "(text|content-desc)=\"[^\"]*(הפעל|המשך|צפייה|Play|Resume|Watch|Continue)[^\"]*\""
        while Date() < deadline {
            if let xml = await shell("uiautomator dump /sdcard/tvr_ui.xml >/dev/null 2>&1; cat /sdcard/tvr_ui.xml; rm -f /sdcard/tvr_ui.xml",
                                     host: h, timeout: 8),
               xml.range(of: pattern, options: .regularExpression) != nil {
                return true
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
        }
        return false
    }

    /// Is Nuvio the app on screen right now?
    func nuvioInForeground(host h: String) async -> Bool {
        guard let out = await shell("dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | head -2", host: h, timeout: 4) else { return false }
        return out.contains("com.nuvio")
    }

    enum NuvioState { case idle, loading, playing, paused }

    /// What Nuvio's player is doing, and its package name.
    func nuvioStatus(host h: String) async -> (state: NuvioState, package: String?) {
        guard let out = await shell("dumpsys media_session", host: h, timeout: 5) else { return (.idle, nil) }
        var pkg: String?
        var best: (state: NuvioState, package: String?) = (.idle, nil)
        for raw in out.split(separator: "\n") {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("package=") { pkg = String(l.dropFirst(8)) }
            guard let owner = pkg, owner.contains("com.nuvio"),
                  let r = l.range(of: "state=PlaybackState {state=") else { continue }
            let v = l[r.upperBound...]
            func isState(_ number: String, _ name: String) -> Bool { v.hasPrefix(number + ",") || v.hasPrefix(name) }
            if isState("3", "PLAYING") { return (.playing, owner) }
            if isState("6", "BUFFERING") || isState("8", "CONNECTING") { best = (.loading, owner) }
            else if isState("2", "PAUSED"), best.state == .idle { best = (.paused, owner) }
        }
        return best
    }

    /// Is Nuvio currently playing (or loading) a video?
    func nuvioIsPlaying(host h: String) async -> Bool {
        let st = await nuvioStatus(host: h).state
        return st == .playing || st == .loading
    }

    /// Opens a link in a fresh screen. Nuvio ignores a new title while another title page is on top,
    /// even when it waits in the background, so its old screens are closed first. The app itself stays loaded.
    func openFresh(link: String, host h: String) async -> Bool {
        let safe = link.filter { $0.isASCII && ($0.isLetter || $0.isNumber || ":/._-".contains($0)) }
        guard let out = await shell("am start --activity-clear-task -a android.intent.action.VIEW -d '\(safe)' 2>&1",
                                    host: h, timeout: 12) else { return false }
        return out.contains("Starting") && !out.contains("Error")
    }

    /// Starts a movie or one episode, the way Nuvio's own row on the TV's home screen does. The link itself means nothing to it.
    func openStream(content: String, video: String, name: String, poster: String?, episode: Episode?, host h: String) async -> Bool {
        func quoted(_ s: String) -> String {
            "'" + s.replacingOccurrences(of: "'", with: "’").filter { !$0.isNewline } + "'"
        }
        var cmd = "am start --activity-clear-task -a android.intent.action.VIEW -d 'nuvio://episode' --es launchMode stream --es contentType \(episode == nil ? "movie" : "series")"
        cmd += " --es contentId \(quoted(content)) --es videoId \(quoted(video)) --es name \(quoted(name.isEmpty ? "-" : name))"
        if let episode { cmd += " --ei season \(episode.season) --ei episode \(episode.number)" }
        if let t = episode?.name, !t.isEmpty { cmd += " --es episodeTitle \(quoted(t))" }
        if let poster { cmd += " --es poster \(quoted(poster))" }
        guard let out = await shell(cmd + " 2>&1", host: h, timeout: 12) else { return false }
        return out.contains("Starting") && !out.contains("Error")
    }

    func installedPackages(host h: String) async -> [String] {
        guard let out = await shell("pm list packages -3", host: h) else { return [] }
        return out.split(separator: "\n")
            .compactMap { line -> String? in
                let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
                return l.hasPrefix("package:") ? String(l.dropFirst(8)) : nil
            }
            .sorted()
    }

    /// Title of what is playing in the given app, from the Android media session.
    func mediaTitle(package pkg: String?, host h: String) async -> String? {
        await mediaInfo(package: pkg, host: h)?.title
    }

    // MARK: seeking (Helper/TVMedia.java – a tiny file run on the TV, nothing is installed)

    private func helper(_ args: String, host h: String) async -> [String]? {
        let cmd = "\(Self.helperSetup) CLASSPATH=\(Self.helperPath) app_process / TVMedia \(args) 2>&1"
        guard let out = await shell(cmd, host: h, timeout: 8),
              let line = out.split(separator: "\n").first(where: { $0.hasPrefix("TVR ") }) else { return nil }
        return line.split(separator: " ").dropFirst().map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static let helperPath = "/data/local/tmp/tvremote_media_2.jar"
    private static var helperSetup: String {
        "rm -f /data/local/tmp/tvremote_media_1.jar; [ -s \(helperPath) ] || echo \(helperJar) | base64 -d > \(helperPath);"
    }

    private static func safe(_ pkg: String) -> String {
        pkg.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_") }
    }

    /// Length in seconds of what is playing in that app.
    func mediaDuration(package pkg: String, host h: String) async -> Double? {
        guard let ms = (await helper("get \(Self.safe(pkg))", host: h))?.first.flatMap(Double.init), ms > 0 else { return nil }
        return ms / 1000
    }

    /// Jumps to an exact position.
    func seek(package pkg: String, to seconds: Double, host h: String) async -> Bool {
        (await helper("seek \(Self.safe(pkg)) \(Int(seconds * 1000))", host: h))?.first == "ok"
    }

    private static let helperJar = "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"

    /// Title of what's playing, plus season/episode when the app puts them in its metadata.
    func mediaInfo(package pkg: String?, host h: String) async -> MediaInfo? {
        await mediaReport(package: pkg, host: h).info
    }

    /// `answered` tells "nothing is playing" apart from "the TV didn't reply".
    func mediaReport(package pkg: String?, host h: String) async -> (answered: Bool, info: MediaInfo?) {
        guard let out = await shell("dumpsys media_session; echo; cat /proc/uptime", host: h, timeout: 6),
              out.lowercased().contains("session") else { return (false, nil) }
        // Milliseconds since the TV booted – the clock that "updated=" uses.
        let now = (out.split(separator: "\n").last?.split(separator: " ").first).flatMap { Double($0) }.map { $0 * 1000 }
        var currentPkg: String?
        var fallback: MediaInfo?
        var playing = false
        var ended = false
        var position: Double?
        for raw in out.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("package=") {
                currentPkg = String(line.dropFirst(8))
                playing = false
                ended = false
                position = nil
            } else if line.contains("state=PlaybackState {state=") {
                playing = ["{state=3", "{state=6", "{state=PLAYING", "{state=BUFFERING"].contains { line.contains($0) }
                ended = ["{state=0,", "{state=1,", "{state=NONE", "{state=STOPPED"].contains { line.contains($0) }
                func number(_ name: String) -> Double? {
                    guard let r = line.range(of: ", \(name)=") else { return nil }
                    return Double(line[r.upperBound...].prefix { $0.isNumber || $0 == "." || $0 == "-" })
                }
                if let pos = number("position") {
                    var ms = pos
                    if let now, let at = number("updated"), let speed = number("speed"), speed > 0, now > at {
                        ms += (now - at) * speed
                    }
                    position = max(0, ms / 1000)
                }
            } else if line.contains("metadata:"), let r = line.range(of: "description=") {
                var t = String(line[r.upperBound...])
                if let comma = t.range(of: ", ") { t = String(t[..<comma.lowerBound]) }
                t = t.trimmingCharacters(in: .whitespaces)
                guard !t.isEmpty, t != "null", !ended else { continue }
                let ep = parseEpisodeTag(line)
                let info = MediaInfo(title: t, season: ep?.0, episode: ep?.1, playing: playing,
                                     package: currentPkg, position: position)
                if let pkg, currentPkg == pkg { return (true, info) }
                if fallback == nil { fallback = info }
            }
        }
        return (true, pkg == nil ? fallback : nil)
    }
}

/// The RSA key this iPhone uses to identify itself to ADB.
enum ADBKey {
    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("adbkey.der")
    }

    static let privateKey: SecKey? = {
        let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                    kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
                                    kSecAttrKeySizeInBits as String: 2048]
        if let d = try? Data(contentsOf: url),
           let k = SecKeyCreateWithData(d as CFData, attrs as CFDictionary, nil) {
            return k
        }
        let gen: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                  kSecAttrKeySizeInBits as String: 2048]
        guard let k = SecKeyCreateRandomKey(gen as CFDictionary, nil) else { return nil }
        if let d = SecKeyCopyExternalRepresentation(k, nil) as Data? { try? d.write(to: url) }
        return k
    }()

    /// ADB signs the 20-byte token as if it were a SHA-1 digest.
    static func sign(_ token: Data) -> Data? {
        guard let k = privateKey, token.count == 20 else { return nil }
        return SecKeyCreateSignature(k, .rsaSignatureDigestPKCS1v15SHA1, token as CFData, nil) as Data?
    }

    /// Public key in Android's own format, base64, plus a name.
    static func publicKeyBlob() -> Data {
        guard let k = privateKey, let pub = SecKeyCopyPublicKey(k),
              let der = SecKeyCopyExternalRepresentation(pub, nil) as Data?,
              let parts = CertUtil.parseRSAPublic(der) else { return Data() }

        var m = [UInt8](parts.0)
        while m.count > 256, m.first == 0 { m.removeFirst() }
        while m.count < 256 { m.insert(0, at: 0) }
        // little-endian 32-bit words, least significant first
        var n = [UInt32](repeating: 0, count: 64)
        for i in 0..<64 {
            let o = 256 - (i + 1) * 4
            n[i] = UInt32(m[o]) << 24 | UInt32(m[o + 1]) << 16 | UInt32(m[o + 2]) << 8 | UInt32(m[o + 3])
        }
        // n0inv = -1 / n[0] mod 2^32
        var inv: UInt32 = 1
        for _ in 0..<5 { inv = inv &* (2 &- n[0] &* inv) }
        let n0inv = 0 &- inv
        // rr = 2^4096 mod n
        let N = n + [0]
        var r = [UInt32](repeating: 0, count: 65)
        r[0] = 1
        for _ in 0..<4096 {
            var carry: UInt32 = 0
            for i in 0..<65 {
                let v = r[i]
                r[i] = (v << 1) | carry
                carry = v >> 31
            }
            if geq(r, N) { subtract(&r, N) }
        }
        var blob = Data()
        func put(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { blob.append(contentsOf: $0) } }
        put(64); put(n0inv)
        n.forEach(put)
        r.prefix(64).forEach(put)
        put(65537)
        return Data((blob.base64EncodedString() + " tvremote@iphone\0").utf8)
    }

    private static func geq(_ a: [UInt32], _ b: [UInt32]) -> Bool {
        for i in stride(from: a.count - 1, through: 0, by: -1) where a[i] != b[i] {
            return a[i] > b[i]
        }
        return true
    }

    private static func subtract(_ a: inout [UInt32], _ b: [UInt32]) {
        var borrow: UInt64 = 0
        for i in 0..<a.count {
            let d = Int64(a[i]) - Int64(b[i]) - Int64(borrow)
            if d < 0 { a[i] = UInt32(truncatingIfNeeded: d + (1 << 32)); borrow = 1 }
            else { a[i] = UInt32(d); borrow = 0 }
        }
    }
}


struct MediaInfo {
    var title: String
    var season: Int?
    var episode: Int?
    var playing = false
    var package: String?
    var position: Double?        // seconds
}

/// Finds "S13:E16" (what Nuvio sends), "S03E05", "עונה 3 פרק 5", "Season 3 Episode 5" or "3x05" in a text.
func parseEpisodeTag(_ text: String) -> (Int, Int)? {
    let patterns = [
        #"(?<![A-Za-z])S(\d{1,4})\s*[:.\-_]?\s*E(\d{1,4})"#,
        #"עונה\s*(\d{1,2}).{0,20}?פרק\s*(\d{1,3})"#,
        #"Season\s*(\d{1,2}).{0,20}?Episode\s*(\d{1,3})"#,
        #"\b(\d{1,2})x(\d{2})\b"#,
    ]
    for p in patterns {
        guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges == 3,
              let r1 = Range(m.range(at: 1), in: text), let r2 = Range(m.range(at: 2), in: text),
              let a = Int(text[r1]), let b = Int(text[r2]), a > 0, b > 0 else { continue }
        return (a, b)
    }
    return nil
}
