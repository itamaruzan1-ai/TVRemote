import Foundation
import Network
import Security

private final class CertBox { var cert: SecCertificate? }

/// A TLS connection (with our client certificate) that sends and receives
/// length-prefixed (varint) protobuf messages – the Android TV Remote framing.
final class FramedTLS {
    enum Event {
        case ready
        case message(Data)
        case closed(Error?)
    }

    private let conn: NWConnection
    private let box = CertBox()
    private var buffer = Data()
    private let queue: DispatchQueue
    private var finished = false
    var onEvent: ((Event) -> Void)?

    var serverCertificate: SecCertificate? { box.cert }

    init(host: String, port: UInt16, identity: SecIdentity, queue: DispatchQueue) {
        self.queue = queue
        let tls = NWProtocolTLS.Options()
        let sec = tls.securityProtocolOptions
        if let sid = sec_identity_create(identity) {
            sec_protocol_options_set_local_identity(sec, sid)
        }
        sec_protocol_options_set_min_tls_protocol_version(sec, .TLSv12)
        let box = self.box
        // The TV uses a self-signed certificate – accept it and remember it
        // (its public key is part of the pairing secret).
        sec_protocol_options_set_verify_block(sec, { _, trust, complete in
            let t = sec_trust_copy_ref(trust).takeRetainedValue()
            if let chain = SecTrustCopyCertificateChain(t) as? [SecCertificate], let first = chain.first {
                box.cert = first
            }
            complete(true)
        }, queue)

        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 4
        tcp.keepaliveCount = 3
        tcp.connectionTimeout = 6
        tcp.noDelay = true
        let params = NWParameters(tls: tls, tcp: tcp)
        conn = NWConnection(host: NWEndpoint.Host(host),
                            port: NWEndpoint.Port(rawValue: port) ?? 6466,
                            using: params)
    }

    func start() {
        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.onEvent?(.ready)
                self.receive()
            case .failed(let e):
                self.finish(e)
            case .waiting(let e):
                // Host not reachable / refused – treat as failure so the caller can retry.
                self.finish(e)
            case .cancelled:
                self.finish(nil)
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    func cancel() {
        conn.cancel()
    }

    private func finish(_ error: Error?) {
        guard !finished else { return }
        finished = true
        conn.stateUpdateHandler = nil
        conn.cancel()
        onEvent?(.closed(error))
    }

    func send(_ payload: Data) {
        var frame = PB()
        frame.varint(UInt64(payload.count))
        frame.data.append(payload)
        conn.send(content: frame.data, completion: .contentProcessed { [weak self] err in
            if let err { self?.queue.async { self?.finish(err) } }
        })
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                self.drain()
            }
            if let error {
                self.finish(error)
            } else if isComplete {
                self.finish(nil)
            } else if !self.finished {
                self.receive()
            }
        }
    }

    private func drain() {
        while true {
            let b = [UInt8](buffer)
            var i = 0
            var len: UInt64 = 0
            var shift: UInt64 = 0
            var ok = false
            while i < b.count && i < 10 {
                let byte = b[i]
                i += 1
                len |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { ok = true; break }
                shift += 7
            }
            guard ok, b.count >= i + Int(len) else { return }
            let msg = Data(b[i..<(i + Int(len))])
            buffer = Data(b[(i + Int(len))...])
            onEvent?(.message(msg))
        }
    }
}

enum CertUtil {
    static let identity: SecIdentity? = {
        guard let url = Bundle.main.url(forResource: "client", withExtension: "p12"),
              let d = try? Data(contentsOf: url) else { return nil }
        var items: CFArray?
        let opts = [kSecImportExportPassphrase as String: "tvremote"] as CFDictionary
        let st = SecPKCS12Import(d as CFData, opts, &items)
        guard st == errSecSuccess,
              let arr = items as? [[String: Any]],
              let first = arr.first,
              let id = first[kSecImportItemIdentity as String] else { return nil }
        return (id as! SecIdentity)
    }()

    static var clientCertificate: SecCertificate? {
        guard let identity else { return nil }
        var cert: SecCertificate?
        SecIdentityCopyCertificate(identity, &cert)
        return cert
    }

    /// RSA (modulus, exponent) with leading zero bytes stripped.
    static func rsaParts(_ cert: SecCertificate) -> (Data, Data)? {
        guard let key = SecCertificateCopyKey(cert),
              let ext = SecKeyCopyExternalRepresentation(key, nil) as Data? else { return nil }
        return parseRSAPublic(ext)
    }

    /// Parses a PKCS#1 RSAPublicKey (DER) into (modulus, exponent).
    static func parseRSAPublic(_ ext: Data) -> (Data, Data)? {
        let b = [UInt8](ext)
        var i = 0

        func readLen() -> Int? {
            guard i < b.count else { return nil }
            var l = Int(b[i]); i += 1
            if l & 0x80 != 0 {
                let n = l & 0x7F
                l = 0
                for _ in 0..<n {
                    guard i < b.count else { return nil }
                    l = (l << 8) | Int(b[i]); i += 1
                }
            }
            return l
        }
        func readInt() -> Data? {
            guard i < b.count, b[i] == 0x02 else { return nil }
            i += 1
            guard let l = readLen(), i + l <= b.count else { return nil }
            var bytes = Array(b[i..<(i + l)])
            i += l
            while bytes.count > 1 && bytes.first == 0 { bytes.removeFirst() }
            return Data(bytes)
        }

        guard b.first == 0x30 else { return nil }
        i = 1
        guard readLen() != nil, let mod = readInt(), let exp = readInt() else { return nil }
        return (mod, exp)
    }
}
