import Foundation
import SwiftUI
import WidgetKit

/// Owns everything about one light: its state, catalogue (effects, palettes,
/// presets), the live connection, and every command the UI can send.
@MainActor
final class DeviceController: ObservableObject, Identifiable {
    enum Connection: Equatable {
        case connecting
        case online
        case offline(String)

        var isOnline: Bool { self == .online }
    }

    @Published private(set) var device: SavedDevice
    @Published private(set) var state: WLEDState?
    @Published private(set) var info: WLEDInfo?
    @Published private(set) var effects: [EffectItem] = []
    @Published private(set) var palettes: [PaletteItem] = []
    @Published private(set) var presets: [WLEDPreset] = []
    @Published private(set) var connection: Connection = .connecting
    @Published private(set) var isLiveConnected = false
    @Published private(set) var lastUpdated: Date?
    @Published var selectedColorSlot = 0
    @Published var toast: String?

    /// Live LED frames are published separately so 30 fps updates don't
    /// redraw every screen that shows this light.
    let live = LiveFeed()

    nonisolated var id: UUID { deviceID }
    private let deviceID: UUID

    private(set) var client: WLEDClient?
    private(set) var socket: WLEDSocket?
    private var pollTask: Task<Void, Never>?
    private var demoRenderer: DemoLiveRenderer?
    private var liveViewers = 0
    private var pending: [String: [String: Any]] = [:]
    private var pendingTasks: [String: Task<Void, Never>] = [:]
    private var catalogLoaded = false
    private var isActive = false
    private var suppressSocketUntil = Date.distantPast

    init(device: SavedDevice) {
        self.device = device
        self.deviceID = device.id
        self.client = WLEDClient.make(for: device)
        if device.isDemo {
            self.socket = nil
        } else {
            self.socket = WLEDSocket(host: device.host)
        }
        configureSocket()
    }

    func update(device newValue: SavedDevice) {
        let hostChanged = newValue.host != device.host
        device = newValue
        if hostChanged {
            deactivate()
            client = WLEDClient.make(for: newValue)
            socket = newValue.isDemo ? nil : WLEDSocket(host: newValue.host)
            configureSocket()
            catalogLoaded = false
            activate()
        }
    }

    private func configureSocket() {
        socket?.onState = { [weak self] state, info in
            guard let self else { return }
            // Ignore echoes for a moment after a local change so sliders don't jump.
            guard Date() > self.suppressSocketUntil else { return }
            self.state = state
            if let info { self.info = info }
            self.connection = .online
            self.lastUpdated = Date()
        }
        socket?.onFrame = { [weak self] frame in
            self?.live.frame = frame
        }
        socket?.onConnectionChange = { [weak self] connected in
            self?.isLiveConnected = connected
        }
    }

    // MARK: Lifecycle

    func activate() {
        guard !isActive else { return }
        isActive = true
        socket?.start()
        if liveViewers > 0 { startLive() }
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            await self?.refresh(full: true)
            while !Task.isCancelled {
                let interval: UInt64 = (self?.isLiveConnected ?? false) ? 30 : 5
                try? await Task.sleep(nanoseconds: interval * 1_000_000_000)
                guard !Task.isCancelled else { break }
                await self?.refresh(full: false)
            }
        }
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        pollTask?.cancel()
        pollTask = nil
        socket?.stop()
        demoRenderer?.stop()
        saveSnapshot()
    }

    func refresh(full: Bool = true) async {
        guard let client else {
            connection = .offline("That address doesn't look right.")
            return
        }
        do {
            if full || effects.isEmpty {
                let response = try await client.fetchFull()
                if Date() > suppressSocketUntil, let s = response.state { state = s }
                if let i = response.info { info = i }
                if let names = response.effects { mergeEffectNames(names) }
                if let names = response.palettes { mergePaletteNames(names) }
            } else {
                let (s, i) = try await client.fetchStateAndInfo()
                if Date() > suppressSocketUntil { state = s }
                if let i { info = i }
            }
            connection = .online
            lastUpdated = Date()
            SleepTimerActivityManager.sync(device: device, state: state)
            if !catalogLoaded {
                catalogLoaded = true
                await loadCatalog()
            }
        } catch {
            connection = .offline((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// Re-reads effects, palettes (including custom ones) and presets.
    func refreshCatalog() async {
        catalogLoaded = false
        await refresh(full: true)
    }

    private func loadCatalog() async {
        guard let client else { return }
        let fxTask = Task { try? await client.fetchEffectData() }
        let paletteTask = Task { await client.fetchPaletteGradients() }
        let presetTask = Task { try? await client.fetchPresets() }

        if let data = await fxTask.value, !data.isEmpty {
            effects = effects.map { item in
                var e = item
                if item.id < data.count { e.meta = EffectMeta.parse(data[item.id], effectID: item.id) }
                return e
            }
        }
        let g = await paletteTask.value
        if !g.isEmpty {
            palettes = palettes.map { p in
                var q = p
                q.gradient = g[p.id]
                return q
            }
        }
        if let list = await presetTask.value { presets = list }
    }

    func reloadPresets() async {
        guard let client else { return }
        if let list = try? await client.fetchPresets() { presets = list }
    }

    private func mergeEffectNames(_ names: [String]) {
        let old = Dictionary(uniqueKeysWithValues: effects.map { ($0.id, $0.meta) })
        effects = names.enumerated().compactMap { i, name -> EffectItem? in
            if EffectItem.isPlaceholder(name) { return nil }
            return EffectItem(id: i, name: name, meta: old[i] ?? (i == 0 ? .solid : .fallback))
        }
    }

    private func mergePaletteNames(_ names: [String]) {
        let old = Dictionary(uniqueKeysWithValues: palettes.map { ($0.id, $0.gradient) })
        var list = names.enumerated().compactMap { i, name -> PaletteItem? in
            if EffectItem.isPlaceholder(name) { return nil }
            return PaletteItem(id: i, name: name, gradient: old[i] ?? nil)
        }
        // Custom palettes uploaded to the device use IDs 255, 254, ...
        let customCount = info?.cpalcount ?? 0
        if customCount > 0 {
            for k in 0..<customCount {
                let id = 255 - k
                list.append(PaletteItem(id: id, name: "~ Custom \(k + 1) ~", gradient: old[id] ?? nil))
            }
        }
        palettes = list
    }

    // MARK: Live preview

    func beginLiveView() {
        liveViewers += 1
        if liveViewers == 1, isActive { startLive() }
    }

    func endLiveView() {
        liveViewers = max(0, liveViewers - 1)
        if liveViewers == 0 { stopLive() }
    }

    private func startLive() {
        if device.isDemo {
            if demoRenderer == nil {
                demoRenderer = DemoLiveRenderer { [weak self] frame in self?.live.frame = frame }
            }
            demoRenderer?.start()
        } else {
            socket?.setLiveView(true)
        }
    }

    private func stopLive() {
        demoRenderer?.stop()
        socket?.setLiveView(false)
    }

    // MARK: Sending

    /// Sends a patch right away (and updates the UI immediately).
    func send(_ patch: [String: Any], refreshAfter: Bool = false) {
        applyLocally(patch)
        transmit(patch, wantState: refreshAfter)
    }

    /// Sends at most once per interval while a slider is being dragged.
    /// `final: true` (finger lifted) always sends straight away.
    func sendThrottled(_ key: String, _ patch: [String: Any], final: Bool) {
        applyLocally(patch)
        if final || !AppSettings.liveSliders {
            pendingTasks[key]?.cancel()
            pendingTasks[key] = nil
            pending[key] = nil
            if final { transmit(patch, wantState: false) }
            return
        }
        pending[key] = patch
        guard pendingTasks[key] == nil else { return }
        let interval = AppSettings.sliderInterval
        pendingTasks[key] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.pendingTasks[key] = nil
            if let p = self.pending.removeValue(forKey: key) {
                self.transmit(p, wantState: false)
            }
        }
    }

    private func applyLocally(_ patch: [String: Any]) {
        suppressSocketUntil = Date().addingTimeInterval(0.6)
        if state == nil { state = WLEDState() }
        state?.apply(patch)
    }

    private func transmit(_ patch: [String: Any], wantState: Bool) {
        if !wantState, let socket, socket.send(patch) { return }
        guard let client else { return }
        Task { [weak self] in
            do {
                let new = try await client.send(patch, returnState: true)
                guard let self else { return }
                if let new, Date() > self.suppressSocketUntil || wantState {
                    self.state = new
                }
                self.connection = .online
            } catch {
                self?.connection = .offline((error as? LocalizedError)?.errorDescription ?? "Couldn't reach the light.")
            }
        }
    }

    private func saveSnapshot() {
        guard let state else { return }
        DeviceStore.updateSnapshot(id: device.id, on: state.on, brightness: state.bri, color: state.mainSegment?.color(0))
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Derived values

    var isOn: Bool { state?.isOn ?? false }
    var brightness: Int { state?.brightness ?? 0 }
    var segments: [Segment] { state?.segments ?? [] }
    var mainSegment: Segment? { state?.mainSegment }
    var targetSegments: [Segment] { state?.selectedSegments ?? [] }
    var targetIDs: [Int] {
        let ids = targetSegments.map { $0.id }
        return ids.isEmpty ? [0] : ids
    }
    var primaryColor: RGBW { mainSegment?.color(0) ?? .black }
    var hasWhite: Bool { info?.hasWhite ?? false }
    var hasCCT: Bool { info?.hasCCT ?? false }
    var ledCount: Int { info?.ledCount ?? segments.map { $0.stop ?? 0 }.max() ?? 0 }
    var maxSegments: Int { info?.leds?.maxseg ?? 16 }
    var is2D: Bool { info?.is2D ?? false }

    var currentEffect: EffectItem? {
        guard let fx = mainSegment?.fx else { return nil }
        return effects.first { $0.id == fx }
    }

    var currentMeta: EffectMeta {
        currentEffect?.meta ?? (mainSegment?.fx == 0 ? .solid : .fallback)
    }

    var currentPalette: PaletteItem? {
        guard let pal = mainSegment?.pal else { return nil }
        return palettes.first { $0.id == pal }
    }

    var currentPreset: WLEDPreset? {
        guard let ps = state?.ps, ps > 0 else { return nil }
        return presets.first { $0.id == ps }
    }

    var isPlaylistRunning: Bool { (state?.pl ?? -1) > 0 }

    func effectName(_ id: Int?) -> String {
        guard let id else { return "—" }
        return effects.first { $0.id == id }?.name ?? "Effect \(id)"
    }

    func paletteName(_ id: Int?) -> String {
        guard let id else { return "—" }
        return palettes.first { $0.id == id }?.name ?? "Palette \(id)"
    }

    // MARK: Master controls

    func setPower(_ on: Bool) {
        Haptics.rigid()
        send(["on": on])
    }

    func togglePower() { setPower(!isOn) }

    func setBrightness(_ bri: Int, final: Bool) {
        let v = max(1, min(255, bri))
        var patch: [String: Any] = ["bri": v]
        if !isOn { patch["on"] = true }
        sendThrottled("bri", patch, final: final)
    }

    func setTransition(tenths: Int) {
        send(["transition": max(0, min(65_535, tenths))])
    }

    func setNightlight(on: Bool, minutes: Int? = nil, mode: NightlightMode? = nil, targetBrightness: Int? = nil) {
        var nl: [String: Any] = ["on": on]
        if let minutes { nl["dur"] = max(1, min(255, minutes)) }
        if let mode { nl["mode"] = mode.rawValue }
        if let targetBrightness { nl["tbri"] = max(0, min(255, targetBrightness)) }
        var patch: [String: Any] = ["nl": nl]
        if on && !isOn { patch["on"] = true }
        send(patch)
        if on {
            SleepTimerActivityManager.start(device: device, minutes: minutes ?? state?.nl?.dur ?? 60, color: primaryColor)
        } else {
            SleepTimerActivityManager.end(deviceID: device.id)
        }
    }

    func setSync(send sendOn: Bool? = nil, receive: Bool? = nil) {
        var u: [String: Any] = [:]
        if let sendOn { u["send"] = sendOn }
        if let receive { u["recv"] = receive }
        send(["udpn": u])
    }

    func releaseLiveOverride() {
        send(["lor": 0])
    }

    // MARK: Segment-targeted controls (apply to selected segments)

    private func segmentPatch(_ fields: [String: Any], ids: [Int]? = nil) -> [String: Any] {
        let list = (ids ?? targetIDs).map { id -> [String: Any] in
            var d = fields
            d["id"] = id
            return d
        }
        return ["seg": list]
    }

    func setColor(_ color: RGBW, slot: Int, final: Bool) {
        var cols: [Any] = [[Int](), [Int](), [Int]()]
        cols[max(0, min(2, slot))] = color.array(includeWhite: hasWhite)
        var patch = segmentPatch(["col": cols])
        if !isOn { patch["on"] = true }
        sendThrottled("col\(slot)", patch, final: final)
    }

    func setColors(_ colors: [RGBW]) {
        let cols: [Any] = colors.prefix(3).map { $0.array(includeWhite: hasWhite) }
        send(segmentPatch(["col": cols]))
    }

    func setSegmentValue(_ key: String, _ value: Int, final: Bool) {
        sendThrottled("seg.\(key)", segmentPatch([key: value]), final: final)
    }

    func setSegmentOption(_ key: String, _ value: Bool) {
        Haptics.selection()
        send(segmentPatch([key: value]))
    }

    func setEffect(_ id: Int) {
        Haptics.selection()
        var fields: [String: Any] = ["fx": id]
        if AppSettings.applyEffectDefaults { fields["fxdef"] = true }
        var patch = segmentPatch(fields)
        if !isOn { patch["on"] = true }
        // Ask for the full state back so effect defaults show up in the sliders.
        send(patch, refreshAfter: AppSettings.applyEffectDefaults)
    }

    func setPalette(_ id: Int) {
        Haptics.selection()
        send(segmentPatch(["pal": id]))
    }

    func randomEffect() {
        let pool = effects.filter { $0.id != 0 && (is2D || !$0.meta.is2D || $0.meta.is1D) }
        if let pick = pool.randomElement() { setEffect(pick.id) }
    }

    func randomPalette() {
        if let pick = palettes.filter({ $0.id > 5 }).randomElement() { setPalette(pick.id) }
    }

    func randomColors() {
        let base = RGBW.random()
        let harmony = ColorHarmony.allCases.randomElement() ?? .triadic
        setColors([base] + harmony.companions(for: base))
    }

    // MARK: Segment management

    func updateSegment(_ id: Int, _ fields: [String: Any], final: Bool = true) {
        if final {
            send(segmentPatch(fields, ids: [id]))
        } else {
            sendThrottled("segedit.\(id)", segmentPatch(fields, ids: [id]), final: false)
        }
    }

    func selectSegment(_ id: Int, exclusive: Bool) {
        Haptics.selection()
        let list: [[String: Any]] = segments.map { seg in
            let selected: Bool = exclusive ? seg.id == id : (seg.id == id ? !seg.isSelected : seg.isSelected)
            return ["id": seg.id, "sel": selected]
        }
        send(["seg": list])
    }

    func selectAllSegments() {
        send(["seg": segments.map { ["id": $0.id, "sel": true] as [String: Any] }])
    }

    func addSegment() {
        let used = Set(segments.map { $0.id })
        guard let newID = (0..<maxSegments).first(where: { !used.contains($0) }) else {
            toast = "This light can't hold more segments."
            return
        }
        let total = max(1, ledCount)
        let lastStop = segments.map { $0.stop ?? 0 }.max() ?? 0
        var patchList: [[String: Any]] = []
        if lastStop < total {
            patchList.append(["id": newID, "start": lastStop, "stop": total, "on": true, "bri": 255, "sel": true])
        } else if let biggest = segments.max(by: { $0.length < $1.length }), biggest.length >= 2 {
            let s = biggest.start ?? 0
            let e = biggest.stop ?? total
            let mid = s + (e - s) / 2
            patchList.append(["id": biggest.id, "stop": mid])
            var fresh: [String: Any] = ["id": newID, "start": mid, "stop": e, "on": true, "bri": 255, "sel": true]
            fresh["fx"] = biggest.fx ?? 0
            fresh["pal"] = biggest.pal ?? 0
            if let col = biggest.col { fresh["col"] = col }
            patchList.append(fresh)
        } else {
            toast = "No room for another segment."
            return
        }
        Haptics.success()
        send(["seg": patchList], refreshAfter: true)
    }

    func deleteSegment(_ id: Int) {
        guard segments.count > 1 else {
            toast = "A light needs at least one segment."
            return
        }
        Haptics.warning()
        send(["seg": [["id": id, "stop": 0] as [String: Any]]], refreshAfter: true)
    }

    /// Replaces all segments with `count` equal parts.
    func splitEvenly(_ count: Int) {
        let total = max(1, ledCount)
        let n = max(1, min(count, min(maxSegments, total)))
        var list: [[String: Any]] = []
        let base = segments.first
        for i in 0..<n {
            let start = total * i / n
            let stop = total * (i + 1) / n
            var d: [String: Any] = ["id": i, "start": start, "stop": stop, "on": true, "sel": true]
            if let base {
                d["fx"] = base.fx ?? 0
                d["pal"] = base.pal ?? 0
                d["sx"] = base.sx ?? 128
                d["ix"] = base.ix ?? 128
            }
            list.append(d)
        }
        for seg in segments where seg.id >= n {
            list.append(["id": seg.id, "stop": 0])
        }
        Haptics.success()
        send(["seg": list], refreshAfter: true)
    }

    func resetSegments() {
        var list: [[String: Any]] = []
        var first: [String: Any] = ["id": 0, "start": 0, "stop": max(1, ledCount), "grp": 1, "spc": 0, "of": 0,
                                    "on": true, "sel": true, "rev": false, "mi": false]
        if is2D, let h = info?.matrix?.h, let w = info?.matrix?.w {
            first["stop"] = w
            first["startY"] = 0
            first["stopY"] = h
        }
        list.append(first)
        for seg in segments where seg.id != 0 { list.append(["id": seg.id, "stop": 0]) }
        Haptics.success()
        send(["seg": list], refreshAfter: true)
    }

    // MARK: Presets & playlists

    func loadPreset(_ id: Int) {
        Haptics.tap()
        send(["ps": id], refreshAfter: true)
    }

    var nextFreePresetID: Int {
        let used = Set(presets.map { $0.id })
        return (1...250).first { !used.contains($0) } ?? 250
    }

    func savePreset(id: Int, name: String, quickLabel: String, includeBrightness: Bool,
                    saveBounds: Bool, selectedOnly: Bool) {
        var patch: [String: Any] = ["psave": id, "n": name, "ib": includeBrightness, "sb": saveBounds]
        if selectedOnly { patch["sc"] = true }
        if !quickLabel.isEmpty { patch["ql"] = quickLabel }
        transmit(patch, wantState: true)
        Haptics.success()
        schedulePresetReload()
    }

    func renamePreset(_ preset: WLEDPreset, name: String, quickLabel: String) {
        var body = JSON.dict(preset.raw) ?? [:]
        body["n"] = name
        if quickLabel.isEmpty { body.removeValue(forKey: "ql") } else { body["ql"] = quickLabel }
        body["psave"] = preset.id
        body["o"] = true
        transmit(body, wantState: true)
        schedulePresetReload()
    }

    func deletePreset(_ id: Int) {
        Haptics.warning()
        presets.removeAll { $0.id == id }
        transmit(["pdel": id], wantState: true)
        schedulePresetReload()
    }

    func savePlaylist(id: Int, name: String, quickLabel: String, definition: PlaylistDefinition) {
        var patch: [String: Any] = ["psave": id, "n": name, "playlist": definition.json, "o": true, "on": true]
        if !quickLabel.isEmpty { patch["ql"] = quickLabel }
        transmit(patch, wantState: true)
        Haptics.success()
        schedulePresetReload()
    }

    func nextPlaylistItem() {
        Haptics.tap()
        send(["np": true])
    }

    private func schedulePresetReload() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            await self?.reloadPresets()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await self?.reloadPresets()
        }
    }

    // MARK: Device

    func reboot() {
        Haptics.warning()
        transmit(["rb": true], wantState: true)
        connection = .connecting
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            await self?.refresh(full: true)
        }
    }

    var webURL: URL? {
        device.isDemo ? nil : HTTPTransport.normalize(device.host)
    }
}

@MainActor
final class LiveFeed: ObservableObject {
    @Published var frame: LiveFrame?
}

/// Renders fake live LED frames for the demo light.
final class DemoLiveRenderer {
    private var timer: Timer?
    private let onFrame: (LiveFrame) -> Void
    private var t: Double = 0
    private let paletteCache: [Int: PaletteGradient]

    init(onFrame: @escaping (LiveFrame) -> Void) {
        self.onFrame = onFrame
        var cache: [Int: PaletteGradient] = [:]
        for (i, p) in DemoData.palettes.enumerated() {
            if let g = PaletteGradient.parse(p.1) { cache[i] = g }
        }
        self.paletteCache = cache
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        t += 1.0 / 30.0
        let snapshot = DemoTransport.shared.snapshot()
        guard let data = JSON.data(snapshot), let state = try? JSONDecoder().decode(WLEDState.self, from: data) else { return }
        let count = 150
        var colors = Array(repeating: RGBW.black, count: count)
        let master = state.isOn ? Double(state.brightness) / 255.0 : 0
        for seg in state.segments where seg.isOn {
            let start = max(0, seg.start ?? 0), stop = min(count, seg.stop ?? count)
            guard stop > start else { continue }
            let slots = seg.colors
            let speed = Double(seg.sx ?? 128) / 128.0
            let pal = paletteCache[seg.pal ?? 0]
            let segBri = Double(seg.bri ?? 255) / 255.0
            let fx = seg.fx ?? 0
            for i in start..<stop {
                let local = Double(i - start) / Double(max(1, stop - start))
                var c: RGBW
                switch fx {
                case 0:
                    c = slots[0]
                case 1:
                    c = Int(t * 2 * speed) % 2 == 0 ? slots[0] : slots[1]
                case 2:
                    let k = 0.15 + 0.85 * (0.5 + 0.5 * sin(t * 2 * speed))
                    c = slots[0].mixed(with: .black, amount: 1 - k)
                case 8:
                    c = RGBW(hsv: HSV(h: (t * 0.1 * speed).truncatingRemainder(dividingBy: 1), s: 1, v: 1))
                case 9:
                    c = RGBW(hsv: HSV(h: (local + t * 0.2 * speed).truncatingRemainder(dividingBy: 1), s: 1, v: 1))
                case 20, 34:
                    let flicker = 0.55 + 0.45 * sin(t * 9 + Double(i) * 1.7) * sin(t * 5.3 + Double(i) * 0.6)
                    c = (pal?.sample(at: max(0, min(1, flicker)), slots: slots) ?? RGBW(r: 255, g: 90, b: 0))
                default:
                    let pos = (local + t * 0.15 * speed).truncatingRemainder(dividingBy: 1)
                    c = pal?.sample(at: pos, slots: slots) ?? slots[0]
                }
                let k = master * segBri
                colors[i] = RGBW(r: Int(Double(c.r) * k), g: Int(Double(c.g) * k), b: Int(Double(c.b) * k), w: Int(Double(c.w) * k))
            }
        }
        onFrame(LiveFrame(colors: colors, width: nil, height: nil))
    }
}

extension PaletteGradient {
    /// Color at a position 0...1.
    func sample(at position: Double, slots: [RGBW]) -> RGBW {
        if isRandom {
            return RGBW(hsv: HSV(h: position, s: 1, v: 1))
        }
        func color(_ s: Stop) -> RGBW {
            switch s {
            case .rgb(_, let c): return c
            case .slot(_, let i): return i < slots.count ? slots[i] : .white
            }
        }
        guard let first = stops.first else { return .black }
        if stops.count == 1 || position <= first.position { return color(first) }
        for i in 1..<stops.count {
            let a = stops[i - 1], b = stops[i]
            if position <= b.position {
                let span = max(0.0001, b.position - a.position)
                return color(a).mixed(with: color(b), amount: (position - a.position) / span)
            }
        }
        return color(stops[stops.count - 1])
    }
}
