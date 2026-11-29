import Foundation

enum WLEDError: LocalizedError {
    case badAddress
    case http(Int)
    case notWLED
    case decoding
    case offline(String)

    var errorDescription: String? {
        switch self {
        case .badAddress: return "That address doesn't look right."
        case .http(let code): return "The light answered with an error (\(code))."
        case .notWLED: return "That device doesn't look like a WLED controller."
        case .decoding: return "Couldn't read the light's response."
        case .offline(let msg): return msg
        }
    }
}

/// Where requests go: a real device over HTTP, or the built-in demo light.
protocol WLEDTransport: AnyObject {
    func get(_ path: String) async throws -> Data
    func post(_ path: String, body: Data) async throws -> Data
    /// Uploads a file to the light's storage (like WLED's /edit page does).
    func upload(filename: String, data: Data) async throws
    var host: String { get }
    var isDemo: Bool { get }
}

final class HTTPTransport: WLEDTransport {
    let host: String
    let baseURL: URL
    let isDemo = false
    private let session: URLSession

    init?(host rawHost: String, timeout: TimeInterval = 6) {
        guard let url = HTTPTransport.normalize(rawHost) else { return nil }
        self.baseURL = url
        self.host = url.host.map { h in url.port.map { "\(h):\($0)" } ?? h } ?? rawHost
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout * 2
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 2
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    /// Accepts "192.168.1.5", "wled.local", "http://10.0.0.2:8080/" etc.
    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "http://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    private func url(_ path: String) -> URL {
        URL(string: baseURL.absoluteString + path) ?? baseURL
    }

    func get(_ path: String) async throws -> Data {
        var req = URLRequest(url: url(path))
        req.httpMethod = "GET"
        return try await perform(req)
    }

    func post(_ path: String, body: Data) async throws -> Data {
        var req = URLRequest(url: url(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        return try await perform(req)
    }

    func upload(filename: String, data: Data) async throws {
        let boundary = "LumenBoundary\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"data\"; filename=\"/\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: application/json\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var req = URLRequest(url: url("/upload"))
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        _ = try await perform(req)
    }

    private func perform(_ req: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: req)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw WLEDError.http(http.statusCode)
            }
            return data
        } catch let e as WLEDError {
            throw e
        } catch let e as URLError {
            switch e.code {
            case .timedOut: throw WLEDError.offline("The light didn't answer in time.")
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                throw WLEDError.offline("Can't reach the light. Is it on the same Wi-Fi?")
            case .notConnectedToInternet, .networkConnectionLost:
                throw WLEDError.offline("Your phone isn't connected to Wi-Fi.")
            default: throw WLEDError.offline(e.localizedDescription)
            }
        }
    }
}

/// A thin, typed wrapper around WLED's JSON API.
struct WLEDClient {
    let transport: WLEDTransport

    init(transport: WLEDTransport) {
        self.transport = transport
    }

    /// Makes a client for a saved device (demo devices use the built-in simulator).
    static func make(for device: SavedDevice, timeout: TimeInterval = 6) -> WLEDClient? {
        if device.isDemo { return WLEDClient(transport: DemoTransport.shared) }
        guard let t = HTTPTransport(host: device.host, timeout: timeout) else { return nil }
        return WLEDClient(transport: t)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw WLEDError.decoding }
    }

    func fetchFull() async throws -> WLEDFullResponse {
        let data = try await transport.get("/json")
        let full = try decode(WLEDFullResponse.self, data)
        guard full.state != nil else { throw WLEDError.notWLED }
        return full
    }

    func fetchStateAndInfo() async throws -> (WLEDState, WLEDInfo?) {
        let data = try await transport.get("/json/si")
        let full = try decode(WLEDFullResponse.self, data)
        guard let s = full.state else { throw WLEDError.notWLED }
        return (s, full.info)
    }

    func fetchState() async throws -> WLEDState {
        try decode(WLEDState.self, try await transport.get("/json/state"))
    }

    func fetchInfo() async throws -> WLEDInfo {
        let info = try decode(WLEDInfo.self, try await transport.get("/json/info"))
        guard info.ver != nil || info.leds != nil else { throw WLEDError.notWLED }
        return info
    }

    /// Sends a partial state. Returns the new full state when `returnState` is true.
    @discardableResult
    func send(_ patch: [String: Any], returnState: Bool = false) async throws -> WLEDState? {
        var body = patch
        if returnState { body["v"] = true }
        guard let data = JSON.data(body) else { throw WLEDError.decoding }
        let response = try await transport.post("/json/state", body: data)
        guard returnState else { return nil }
        return try? decode(WLEDState.self, response)
    }

    func fetchEffectData() async throws -> [String] {
        let data = try await transport.get("/json/fxdata")
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    func fetchEffectNames() async throws -> [String] {
        try decode([String].self, try await transport.get("/json/eff"))
    }

    func fetchPaletteNames() async throws -> [String] {
        try decode([String].self, try await transport.get("/json/pal"))
    }

    /// Fetches gradient previews for every palette (paged on the device).
    func fetchPaletteGradients(maxPages: Int = 40) async -> [Int: PaletteGradient] {
        var result: [Int: PaletteGradient] = [:]
        var page = 0
        var lastPage = 0
        repeat {
            guard let data = try? await transport.get("/json/palx?page=\(page)"),
                  let dict = JSON.dict(data) else { break }
            lastPage = JSON.int(dict["m"]) ?? 0
            if let p = dict["p"] as? [String: Any] {
                for (k, v) in p {
                    if let id = Int(k), let g = PaletteGradient.parse(v) { result[id] = g }
                }
            }
            page += 1
        } while page <= lastPage && page < maxPages
        return result
    }

    func fetchPresets() async throws -> [WLEDPreset] {
        WLEDPreset.parseList(try await transport.get("/presets.json"))
    }

    func fetchPresetsRaw() async throws -> Data {
        try await transport.get("/presets.json")
    }

    func fetchConfigRaw() async throws -> Data {
        try await transport.get("/cfg.json")
    }

    /// Changes device configuration (only the keys given are touched).
    func sendConfig(_ patch: [String: Any]) async throws {
        guard let data = JSON.data(patch) else { throw WLEDError.decoding }
        _ = try await transport.post("/json/cfg", body: data)
    }

    /// Saves a custom palette into slot 0...9 (`palette0.json` … `palette9.json`).
    func uploadPalette(slot: Int, stops: [(position: Int, color: RGBW)]) async throws {
        var arr: [Any] = []
        for s in stops.sorted(by: { $0.position < $1.position }) {
            arr.append(max(0, min(255, s.position)))
            arr.append(s.color.hex)
        }
        guard let data = JSON.data(["palette": arr]) else { throw WLEDError.decoding }
        try await transport.upload(filename: "palette\(max(0, min(9, slot))).json", data: data)
    }

    func restorePresets(_ data: Data) async throws {
        guard JSON.dict(data) != nil else { throw WLEDError.decoding }
        try await transport.upload(filename: "presets.json", data: data)
    }

    func fetchNodes() async throws -> [WLEDNode] {
        WLEDNode.parseList(try await transport.get("/json/nodes"))
    }

    // MARK: Convenience commands

    func setPower(_ on: Bool) async throws { try await send(["on": on]) }
    func togglePower() async throws -> WLEDState? { try await send(["on": "t"], returnState: true) }
    func setBrightness(_ bri: Int) async throws { try await send(["bri": max(1, min(255, bri)), "on": true]) }
    func loadPreset(_ id: Int) async throws { try await send(["ps": id]) }
    func reboot() async throws { try await send(["rb": true]) }
}
