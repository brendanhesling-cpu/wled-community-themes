import Foundation

/// Keeps a WebSocket open to a WLED device for instant state updates and the
/// live LED preview. Reconnects automatically with a gentle backoff.
final class WLEDSocket: NSObject, URLSessionWebSocketDelegate {
    var onState: ((WLEDState, WLEDInfo?) -> Void)?
    var onFrame: ((LiveFrame) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private let url: URL
    private var session: URLSession!
    private var task: URLSessionWebSocketTask?
    private var stopped = true
    private var retry = 0
    private(set) var isConnected = false
    private var wantsLive = false

    init?(host: String) {
        guard let base = HTTPTransport.normalize(host),
              var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        comps.scheme = comps.scheme == "https" ? "wss" : "ws"
        comps.path = "/ws"
        guard let url = comps.url else { return nil }
        self.url = url
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }

    func start() {
        guard stopped else { return }
        stopped = false
        connect()
    }

    func stop() {
        stopped = true
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        setConnected(false)
    }

    func setLiveView(_ enabled: Bool) {
        wantsLive = enabled
        if isConnected { send(["lv": enabled]) }
    }

    @discardableResult
    func send(_ object: [String: Any]) -> Bool {
        guard isConnected, let task, let text = JSON.string(object) else { return false }
        task.send(.string(text)) { _ in }
        return true
    }

    private func connect() {
        guard !stopped else { return }
        let t = session.webSocketTask(with: url)
        t.maximumMessageSize = 1 << 20
        task = t
        t.resume()
        receive(on: t)
    }

    private func receive(on t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            guard let self, t === self.task else { return }
            switch result {
            case .success(let message):
                self.handle(message)
                self.receive(on: t)
            case .failure:
                self.scheduleReconnect()
            }
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        switch message {
        case .string(let text):
            guard let data = text.data(using: .utf8) else { return }
            if let full = try? JSONDecoder().decode(WLEDFullResponse.self, from: data), let s = full.state {
                DispatchQueue.main.async { self.onState?(s, full.info) }
            }
        case .data(let data):
            if let frame = LiveFrame.parse(data) {
                DispatchQueue.main.async { self.onFrame?(frame) }
            }
        @unknown default:
            break
        }
    }

    private func scheduleReconnect() {
        setConnected(false)
        task = nil
        guard !stopped else { return }
        retry += 1
        let delay = min(15.0, pow(1.6, Double(retry)))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.connect()
        }
    }

    private func setConnected(_ value: Bool) {
        guard isConnected != value else { return }
        isConnected = value
        DispatchQueue.main.async { self.onConnectionChange?(value) }
    }

    // MARK: URLSessionWebSocketDelegate

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        guard webSocketTask === task else { return }
        retry = 0
        setConnected(true)
        if wantsLive { send(["lv": true]) }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        guard webSocketTask === task else { return }
        scheduleReconnect()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard task === self.task, error != nil else { return }
        scheduleReconnect()
    }
}
