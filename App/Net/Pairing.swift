import Foundation
import CryptoKit
import UIKit

/// Android TV Remote v2 pairing (port 6467). The TV shows a 6-character code.
final class Pairing {
    enum Event {
        case showCode           // TV is now showing the code
        case wrongCode          // the code doesn't match – try again
        case success
        case failed(String)
    }

    private let host: String
    private let queue = DispatchQueue(label: "pairing")
    private var link: FramedTLS?
    private var done = false
    var onEvent: ((Event) -> Void)?

    private let clientName: String

    init(host: String) {
        self.host = host
        self.clientName = UIDevice.current.name
    }

    private func emit(_ e: Event) {
        DispatchQueue.main.async { self.onEvent?(e) }
    }

    func start() {
        guard let identity = CertUtil.identity else {
            emit(.failed("לא נמצאה תעודת חיבור באפליקציה"))
            return
        }
        let l = FramedTLS(host: host, port: 6467, identity: identity, queue: queue)
        link = l
        l.onEvent = { [weak self] ev in
            guard let self else { return }
            switch ev {
            case .ready:
                let name = self.clientName
                self.send { $0.msg(10) { r in
                    r.string(1, "atvremote")
                    r.string(2, name)
                } }
            case .message(let d):
                self.handle(d)
            case .closed(let err):
                if !self.done {
                    self.done = true
                    self.emit(.failed(err.map { "החיבור נסגר: \($0.localizedDescription)" } ?? "הטלוויזיה סגרה את החיבור"))
                }
            }
        }
        l.start()
    }

    func cancel() {
        done = true
        link?.cancel()
    }

    private func send(_ build: (inout PB) -> Void) {
        let d = PB.make { m in
            m.int(1, 2)      // protocol_version
            m.int(2, 200)    // status OK
            build(&m)
        }
        link?.send(d)
    }

    private func handle(_ d: Data) {
        guard let m = PBMessage(d) else { return }
        if let status = m.int(2), status != 200 {
            done = true
            link?.cancel()
            emit(.failed(status == 402 ? "הקוד נדחה. לחץ \"נסה שוב\" לקבלת קוד חדש" : "הטלוויזיה דחתה את הצימוד (\(status))"))
            return
        }
        if m.has(11) {          // pairing_request_ack → send options
            send { $0.msg(20) { o in
                o.msg(1) { e in e.int(1, 3); e.int(2, 6) }   // HEXADECIMAL, 6 symbols
                o.int(3, 1)                                  // preferred role INPUT
            } }
        } else if m.has(20) {   // options → send configuration
            send { $0.msg(30) { c in
                c.msg(1) { e in e.int(1, 3); e.int(2, 6) }
                c.int(2, 1)
            } }
        } else if m.has(31) {   // configuration_ack → code is on screen
            emit(.showCode)
        } else if m.has(41) {   // secret_ack
            done = true
            link?.cancel()
            emit(.success)
        }
    }

    func submit(code raw: String) {
        let code = raw.trimmingCharacters(in: .whitespaces).uppercased()
        queue.async { [weak self] in
            guard let self else { return }
            guard code.count == 6, let check = UInt8(code.prefix(2), radix: 16),
                  let rest = Data(hex: String(code.dropFirst(2))) else {
                self.emit(.wrongCode); return
            }
            guard let clientCert = CertUtil.clientCertificate,
                  let serverCert = self.link?.serverCertificate,
                  let cp = CertUtil.rsaParts(clientCert),
                  let sp = CertUtil.rsaParts(serverCert) else {
                self.emit(.failed("לא הצלחתי לקרוא את תעודת הטלוויזיה")); return
            }
            var h = SHA256()
            h.update(data: cp.0); h.update(data: cp.1)
            h.update(data: sp.0); h.update(data: sp.1)
            h.update(data: rest)
            let digest = Data(h.finalize())
            guard digest.first == check else {
                self.emit(.wrongCode); return
            }
            self.send { $0.msg(40) { s in s.bytes(1, digest) } }
        }
    }
}

extension Data {
    init?(hex: String) {
        var out = Data()
        var it = hex.makeIterator()
        while let a = it.next() {
            guard let b = it.next(), let v = UInt8(String([a, b]), radix: 16) else { return nil }
            out.append(v)
        }
        self = out
    }
}
