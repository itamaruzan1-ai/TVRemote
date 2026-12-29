import Foundation
import Network

/// Finds Android TV / Google TV devices (Mi Box) on the Wi-Fi via Bonjour.
final class Discovery: ObservableObject {
    @Published var found: [TVDevice] = []
    @Published var searching = false

    private var browser: NWBrowser?
    private var resolving: [String: NWConnection] = [:]
    private let queue = DispatchQueue(label: "discovery")

    func start() {
        stop()
        searching = true
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: "_androidtvremote2._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            for r in results {
                var tag: String?
                if case let .bonjour(txt) = r.metadata { tag = txt["bt"] }
                self?.resolve(r.endpoint, tag)
            }
        }
        b.start(queue: queue)
        browser = b
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.searching = false }
    }

    func stop() {
        browser?.cancel()
        browser = nil
        queue.async { [weak self] in
            self?.resolving.values.forEach { $0.cancel() }
            self?.resolving.removeAll()
        }
        searching = false
    }

    private func resolve(_ endpoint: NWEndpoint, _ tag: String?, tries: Int = 3) {
        guard case let .service(name, _, _, _) = endpoint else { return }
        if resolving[name] != nil { return }
        let params = NWParameters.tcp
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let c = NWConnection(to: endpoint, using: params)
        resolving[name] = c
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c else { return }
            switch state {
            case .ready:
                if case let .hostPort(host, _)? = c.currentPath?.remoteEndpoint {
                    var h = "\(host)"
                    if let pct = h.firstIndex(of: "%") { h = String(h[..<pct]) }
                    let dev = TVDevice(name: name, host: h, tag: tag.flatMap { $0.isEmpty ? nil : $0.uppercased() })
                    DispatchQueue.main.async {
                        // One name has one address: what was heard before is old.
                        self.found.removeAll { $0.host == h || $0.name == name }
                        self.found.append(dev)
                        AddressBook.shared.heard(self.found)
                    }
                }
                c.cancel()
            case .cancelled:
                self.queue.asyncAfter(deadline: .now() + 2) { if self.resolving[name] === c { self.resolving[name] = nil } }
            case .failed:
                self.again(c, endpoint, tag, name, tries)
            default:
                break
            }
        }
        c.start(queue: queue)
        // An address from before the router was restarted may never answer.
        queue.asyncAfter(deadline: .now() + 4) { [weak self, weak c] in
            guard let self, let c, self.resolving[name] === c, c.state != .ready, c.state != .cancelled else { return }
            self.again(c, endpoint, tag, name, tries)
        }
    }

    private func again(_ c: NWConnection, _ endpoint: NWEndpoint, _ tag: String?, _ name: String, _ tries: Int) {
        guard resolving[name] === c else { return }
        resolving[name] = nil
        c.stateUpdateHandler = nil
        c.cancel()
        guard tries > 1 else { return }
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.browser != nil else { return }
            self.resolve(endpoint, tag, tries: tries - 1)
        }
    }
}

/// The router may give a TV another address. The TV is known by what it says about itself, or by its name, and not by its address.
final class AddressBook: ObservableObject {
    static let shared = AddressBook()
    struct Move: Equatable { let from: TVDevice; let to: TVDevice; let sure: Bool }

    /// The TV of the remote seems to have moved; the owner is asked.
    @Published var offer: Move?
    private var refused: Set<String> = []
    private lazy var search = Discovery()
    private var looked = Date.distantPast

    /// Who moved. `sure`: the TV itself says it is the same one, and not only its name.
    static func moves(_ saved: [TVDevice], _ found: [TVDevice]) -> [Move] {
        saved.compactMap { s in
            if let tag = s.tag, let f = found.first(where: { $0.tag == tag }) { return f.host == s.host ? nil : Move(from: s, to: f, sure: true) }
            guard let f = found.first(where: { $0.name == s.name }), f.host != s.host, s.tag == nil || f.tag == nil else { return nil }
            return Move(from: s, to: f, sure: false)
        }
    }

    func heard(_ found: [TVDevice]) {
        let store = Store.shared, remote = RemoteSession.shared
        let quiet = Self.moves(store.devices, found).filter { $0.from.host != store.defaultHost }
        if !quiet.isEmpty { store.move(quiet.map { ($0.from.host, $0.to) }) }
        if !remote.isConnected, let m = Self.moves(store.devices, found).first(where: { $0.from.host == store.defaultHost }) {
            if m.sure { go(m) } else if !refused.contains(m.to.host), offer != m { offer = m }
        }
        // From now on it is known also by what it says about itself.
        for f in found {
            guard let tag = f.tag, let d = store.devices.first(where: { $0.host == f.host }), d.tag == nil, d.name == f.name || d.name.hasPrefix("Mi Box (") else { continue }
            store.upsert(TVDevice(name: f.name, host: f.host, paired: d.paired, tag: tag))
        }
    }

    func go(_ m: Move) {
        offer = nil
        Store.shared.move([(m.from.host, m.to)])
        RemoteSession.shared.connect(to: Store.shared.defaultDevice)
    }
    func refuse() {
        if let o = offer { refused.insert(o.to.host) }
        offer = nil
    }

    /// The TV doesn't answer: maybe it is somewhere else.
    func look() {
        guard Date().timeIntervalSince(looked) > 20 else { return }
        looked = Date()
        search.found = []
        search.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in self?.search.stop() }
    }
}
