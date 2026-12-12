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
        let b = NWBrowser(for: .bonjour(type: "_androidtvremote2._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            for r in results { self?.resolve(r.endpoint) }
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

    private func resolve(_ endpoint: NWEndpoint) {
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
                    let dev = TVDevice(name: name, host: h)
                    DispatchQueue.main.async {
                        if !self.found.contains(where: { $0.host == h }) { self.found.append(dev) }
                    }
                }
                c.cancel()
            case .failed, .cancelled:
                self.queue.asyncAfter(deadline: .now() + 2) { self.resolving[name] = nil }
            default:
                break
            }
        }
        c.start(queue: queue)
    }
}
