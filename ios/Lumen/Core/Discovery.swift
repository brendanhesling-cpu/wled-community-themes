import Foundation
import Network
import Darwin

struct DiscoveredDevice: Identifiable, Hashable {
    var host: String
    var name: String
    var mac: String?
    var version: String?
    var ledCount: Int?
    var id: String { mac ?? host }
}

/// Finds WLED controllers on the local network using Bonjour (`_wled._tcp`),
/// and asks each one about the other WLED nodes it knows.
@MainActor
final class DiscoveryService: ObservableObject {
    @Published private(set) var found: [DiscoveredDevice] = []
    @Published private(set) var isScanning = false
    @Published private(set) var permissionProblem = false

    private var browser: NWBrowser?
    private var resolving: [String: NWConnection] = [:]
    private var probedHosts: Set<String> = []

    func start(knownHosts: [String] = []) {
        stop()
        found = []
        probedHosts = []
        isScanning = true
        permissionProblem = false

        let params = NWParameters()
        params.includePeerToPeer = false
        let b = NWBrowser(for: .bonjour(type: "_wled._tcp", domain: nil), using: params)
        b.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .failed, .waiting:
                    self.permissionProblem = true
                default:
                    break
                }
            }
        }
        b.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in self?.handle(results) }
        }
        b.start(queue: .main)
        browser = b

        for host in knownHosts { probeNodes(of: host) }

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            self?.isScanning = false
        }
    }

    func stop() {
        browser?.cancel()
        browser = nil
        for (_, c) in resolving { c.cancel() }
        resolving = [:]
        isScanning = false
    }

    @Published private(set) var subnetProgress: Double?

    /// Checks every address on the phone's Wi-Fi subnet for a WLED light.
    /// Slower than Bonjour, but finds lights with mDNS turned off.
    func scanSubnet() {
        guard subnetProgress == nil, let ip = DiscoveryService.localIPv4() else {
            if DiscoveryService.localIPv4() == nil { permissionProblem = true }
            return
        }
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return }
        let prefix = parts.prefix(3).joined(separator: ".")
        subnetProgress = 0
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 1.5
        config.httpMaximumConnectionsPerHost = 1
        let session = URLSession(configuration: config)
        Task { @MainActor [weak self] in
            var done = 0
            let hosts = (1...254).map { "\(prefix).\($0)" }
            for batch in stride(from: 0, to: hosts.count, by: 32) {
                let slice = Array(hosts[batch..<min(hosts.count, batch + 32)])
                let results = await withTaskGroup(of: (String, WLEDInfo?).self, returning: [(String, WLEDInfo?)].self) { group in
                    for host in slice {
                        group.addTask {
                            guard let url = URL(string: "http://\(host)/json/info"),
                                  let response = try? await session.data(from: url),
                                  let info = try? JSONDecoder().decode(WLEDInfo.self, from: response.0),
                                  info.ver != nil else { return (host, nil) }
                            return (host, info)
                        }
                    }
                    var collected: [(String, WLEDInfo?)] = []
                    for await r in group { collected.append(r) }
                    return collected
                }
                done += slice.count
                guard let self else { return }
                self.subnetProgress = Double(done) / 254
                for (host, info) in results {
                    guard let info else { continue }
                    let d = DiscoveredDevice(host: host, name: info.name ?? host, mac: info.mac,
                                             version: info.ver, ledCount: info.leds?.count)
                    if !self.found.contains(where: { $0.id == d.id }) {
                        self.found.append(d)
                        self.found.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                    }
                }
            }
            self?.subnetProgress = nil
            session.invalidateAndCancel()
        }
    }

    static func localIPv4() -> String? {
        var result: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let iface = ptr.pointee
            guard let sa = iface.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: iface.ifa_name)
            guard name == "en0" || (result == nil && name.hasPrefix("en")) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result = String(cString: host)
                if name == "en0" { break }
            }
        }
        return result
    }

    private func handle(_ results: Set<NWBrowser.Result>) {
        for result in results {
            guard case let .service(name, _, _, _) = result.endpoint else { continue }
            guard resolving[name] == nil else { continue }
            resolve(endpoint: result.endpoint, serviceName: name)
        }
    }

    /// Opens a short TCP connection just to learn the service's IPv4 address.
    private func resolve(endpoint: NWEndpoint, serviceName: String) {
        let params = NWParameters.tcp
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let conn = NWConnection(to: endpoint, using: params)
        resolving[serviceName] = conn
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                var host: String?
                if let remote = conn.currentPath?.remoteEndpoint, case let .hostPort(h, port) = remote {
                    var text: String
                    switch h {
                    case .ipv4(let a): text = "\(a)"
                    case .ipv6(let a): text = "[\(a)]"
                    case .name(let n, _): text = n
                    @unknown default: text = "\(serviceName).local"
                    }
                    if let pct = text.firstIndex(of: "%") { text = String(text[..<pct]) }
                    host = port.rawValue == 80 ? text : "\(text):\(port.rawValue)"
                }
                conn.cancel()
                let resolved = host ?? "\(serviceName).local"
                Task { @MainActor in self?.probe(host: resolved, fallbackName: serviceName) }
            case .failed, .cancelled:
                break
            default:
                break
            }
        }
        conn.start(queue: .main)
    }

    private func probe(host: String, fallbackName: String) {
        guard !probedHosts.contains(host) else { return }
        probedHosts.insert(host)
        Task { @MainActor in
            guard let t = HTTPTransport(host: host, timeout: 4) else { return }
            let client = WLEDClient(transport: t)
            guard let info = try? await client.fetchInfo() else { return }
            let device = DiscoveredDevice(host: host, name: info.name ?? fallbackName, mac: info.mac,
                                          version: info.ver, ledCount: info.leds?.count)
            if !found.contains(where: { $0.id == device.id }) {
                found.append(device)
                found.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            }
            probeNodes(of: host)
        }
    }

    /// WLED devices with "sync" enabled keep a list of their neighbours.
    private func probeNodes(of host: String) {
        Task { @MainActor in
            guard let t = HTTPTransport(host: host, timeout: 4) else { return }
            let nodes = (try? await WLEDClient(transport: t).fetchNodes()) ?? []
            for node in nodes { probe(host: node.ip, fallbackName: node.name) }
        }
    }
}
