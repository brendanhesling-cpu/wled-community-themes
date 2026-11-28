import Foundation

// MARK: - State

struct WLEDState: Equatable {
    var on: Bool?
    var bri: Int?
    var transition: Int?
    var ps: Int?
    var pl: Int?
    var nl: Nightlight?
    var udpn: UDPSync?
    var lor: Int?
    var mainseg: Int?
    var seg: [Segment]?

    var isOn: Bool { on ?? false }
    var brightness: Int { bri ?? 0 }
    var segments: [Segment] { seg ?? [] }

    /// The segment WLED treats as "main" (falls back to the first one).
    var mainSegment: Segment? {
        let s = segments
        if let m = mainseg, let found = s.first(where: { $0.id == m }) { return found }
        return s.first(where: { $0.isSelected }) ?? s.first
    }

    var selectedSegments: [Segment] {
        let s = segments.filter { $0.isSelected }
        if s.isEmpty, let m = mainSegment { return [m] }
        return s
    }
}

extension WLEDState: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        on = c.bool("on")
        bri = c.int("bri")
        transition = c.int("transition")
        ps = c.int("ps")
        pl = c.int("pl")
        nl = c.object("nl")
        udpn = c.object("udpn")
        lor = c.int("lor")
        mainseg = c.int("mainseg")
        if let list = try? c.decodeIfPresent([LossySegment].self, forKey: AnyKey("seg")) {
            seg = list.compactMap { $0.value }
        }
    }
}

struct Nightlight: Equatable {
    var on: Bool?
    var dur: Int?
    var mode: Int?
    var tbri: Int?
    var rem: Int?
}

extension Nightlight: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        on = c.bool("on")
        dur = c.int("dur")
        mode = c.int("mode")
        tbri = c.int("tbri")
        rem = c.int("rem")
    }
}

enum NightlightMode: Int, CaseIterable, Identifiable {
    case instant = 0, fade = 1, colorFade = 2, sunrise = 3
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .instant: return "Instant"
        case .fade: return "Fade"
        case .colorFade: return "Color fade"
        case .sunrise: return "Sunrise"
        }
    }
    var systemImage: String {
        switch self {
        case .instant: return "bolt.fill"
        case .fade: return "circle.lefthalf.filled"
        case .colorFade: return "paintpalette.fill"
        case .sunrise: return "sunrise.fill"
        }
    }
}

struct UDPSync: Equatable {
    var send: Bool?
    var recv: Bool?
    var sgrp: Int?
    var rgrp: Int?
}

extension UDPSync: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        send = c.bool("send")
        recv = c.bool("recv")
        sgrp = c.int("sgrp")
        rgrp = c.int("rgrp")
    }
}

// MARK: - Segment

struct Segment: Equatable, Identifiable {
    var id: Int = 0
    var start: Int?
    var stop: Int?
    var len: Int?
    var startY: Int?
    var stopY: Int?
    var grp: Int?
    var spc: Int?
    var of: Int?
    var on: Bool?
    var frz: Bool?
    var bri: Int?
    var cct: Int?
    var set: Int?
    var n: String?
    var col: [[Int]]?
    var fx: Int?
    var sx: Int?
    var ix: Int?
    var pal: Int?
    var c1: Int?
    var c2: Int?
    var c3: Int?
    var sel: Bool?
    var rev: Bool?
    var mi: Bool?
    var rY: Bool?
    var mY: Bool?
    var tp: Bool?
    var o1: Bool?
    var o2: Bool?
    var o3: Bool?
    var si: Int?
    var m12: Int?

    var isOn: Bool { on ?? true }
    var isSelected: Bool { sel ?? false }
    var length: Int { len ?? max(0, (stop ?? 0) - (start ?? 0)) }
    var displayName: String {
        if let n, !n.isEmpty { return n }
        return "Segment \(id + 1)"
    }

    /// Color slot (0...2) as RGBW. Missing slots are black.
    func color(_ slot: Int) -> RGBW {
        guard let col, slot < col.count else { return .black }
        return RGBW(array: col[slot])
    }

    var colors: [RGBW] { (0..<3).map { color($0) } }

    func int(for key: String) -> Int? {
        switch key {
        case "sx": return sx
        case "ix": return ix
        case "c1": return c1
        case "c2": return c2
        case "c3": return c3
        case "fx": return fx
        case "pal": return pal
        case "bri": return bri
        case "cct": return cct
        default: return nil
        }
    }

    func bool(for key: String) -> Bool? {
        switch key {
        case "o1": return o1
        case "o2": return o2
        case "o3": return o3
        default: return nil
        }
    }

    /// Applies a patch (the same dictionary we send to WLED) locally, so the UI
    /// updates instantly instead of waiting for the device to answer.
    mutating func apply(_ patch: [String: Any]) {
        for (key, value) in patch {
            switch key {
            case "start": start = JSON.int(value)
            case "stop": stop = JSON.int(value)
            case "startY": startY = JSON.int(value)
            case "stopY": stopY = JSON.int(value)
            case "grp": grp = JSON.int(value)
            case "spc": spc = JSON.int(value)
            case "of": of = JSON.int(value)
            case "on": on = JSON.bool(value)
            case "frz": frz = JSON.bool(value)
            case "bri": bri = JSON.int(value)
            case "cct": cct = JSON.int(value)
            case "set": set = JSON.int(value)
            case "n": n = value as? String
            case "fx": fx = JSON.int(value)
            case "sx": sx = JSON.int(value)
            case "ix": ix = JSON.int(value)
            case "pal": pal = JSON.int(value)
            case "c1": c1 = JSON.int(value)
            case "c2": c2 = JSON.int(value)
            case "c3": c3 = JSON.int(value)
            case "sel": sel = JSON.bool(value)
            case "rev": rev = JSON.bool(value)
            case "mi": mi = JSON.bool(value)
            case "rY": rY = JSON.bool(value)
            case "mY": mY = JSON.bool(value)
            case "tp": tp = JSON.bool(value)
            case "o1": o1 = JSON.bool(value)
            case "o2": o2 = JSON.bool(value)
            case "o3": o3 = JSON.bool(value)
            case "si": si = JSON.int(value)
            case "m12": m12 = JSON.int(value)
            case "col":
                guard let arr = value as? [Any] else { break }
                var current = col ?? [[0, 0, 0], [0, 0, 0], [0, 0, 0]]
                while current.count < 3 { current.append([0, 0, 0]) }
                for (i, slot) in arr.prefix(3).enumerated() {
                    if let rgb = slot as? [Any], !rgb.isEmpty {
                        current[i] = rgb.compactMap { JSON.int($0) }
                    } else if let hex = slot as? String, let c = RGBW(hex: hex) {
                        current[i] = c.array(includeWhite: true)
                    }
                }
                col = current
            default: break
            }
        }
        if let s = start, let e = stop { len = max(0, e - s) }
    }
}

/// Wraps a segment so one malformed segment can't break the whole list.
private struct LossySegment: Decodable {
    let value: Segment?
    init(from decoder: Decoder) throws {
        value = try? Segment(from: decoder)
    }
}

extension Segment: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.int("id") ?? 0
        start = c.int("start")
        stop = c.int("stop")
        len = c.int("len")
        startY = c.int("startY")
        stopY = c.int("stopY")
        grp = c.int("grp")
        spc = c.int("spc")
        of = c.int("of")
        on = c.bool("on")
        frz = c.bool("frz")
        bri = c.int("bri")
        cct = c.int("cct")
        set = c.int("set")
        n = c.string("n")
        if let arr = try? c.decodeIfPresent([[Int]].self, forKey: AnyKey("col")) {
            col = arr
        } else if let hex = try? c.decodeIfPresent([String].self, forKey: AnyKey("col")) {
            col = hex.map { (RGBW(hex: $0) ?? .black).array(includeWhite: true) }
        }
        fx = c.int("fx")
        sx = c.int("sx")
        ix = c.int("ix")
        pal = c.int("pal")
        c1 = c.int("c1")
        c2 = c.int("c2")
        c3 = c.int("c3")
        sel = c.bool("sel")
        rev = c.bool("rev")
        mi = c.bool("mi")
        rY = c.bool("rY")
        mY = c.bool("mY")
        tp = c.bool("tp")
        o1 = c.bool("o1")
        o2 = c.bool("o2")
        o3 = c.bool("o3")
        si = c.int("si")
        m12 = c.int("m12")
    }
}

extension WLEDState {
    /// Applies a top-level patch locally (optimistic update).
    mutating func apply(_ patch: [String: Any]) {
        for (key, value) in patch {
            switch key {
            case "on":
                if let s = value as? String, s == "t" { on = !(on ?? false) } else { on = JSON.bool(value) }
            case "bri": bri = JSON.int(value)
            case "transition": transition = JSON.int(value)
            case "mainseg": mainseg = JSON.int(value)
            case "ps": ps = JSON.int(value)
            case "lor": lor = JSON.int(value)
            case "nl":
                guard let d = value as? [String: Any] else { break }
                var n = nl ?? Nightlight()
                if let v = JSON.bool(d["on"]) { n.on = v }
                if let v = JSON.int(d["dur"]) { n.dur = v }
                if let v = JSON.int(d["mode"]) { n.mode = v }
                if let v = JSON.int(d["tbri"]) { n.tbri = v }
                nl = n
            case "udpn":
                guard let d = value as? [String: Any] else { break }
                var u = udpn ?? UDPSync()
                if let v = JSON.bool(d["send"]) { u.send = v }
                if let v = JSON.bool(d["recv"]) { u.recv = v }
                udpn = u
            case "seg":
                let patches: [[String: Any]]
                if let arr = value as? [[String: Any]] { patches = arr }
                else if let one = value as? [String: Any] { patches = [one] }
                else { patches = [] }
                var list = seg ?? []
                for p in patches {
                    guard let id = JSON.int(p["id"]) else { continue }
                    if let i = list.firstIndex(where: { $0.id == id }) {
                        if let stop = JSON.int(p["stop"]), stop == 0, p["start"] == nil {
                            list.remove(at: i)
                        } else {
                            list[i].apply(p)
                        }
                    }
                }
                seg = list
            default: break
            }
        }
    }
}

// MARK: - Info

struct WLEDInfo: Equatable {
    var ver: String?
    var vid: Int?
    var leds: LEDInfo?
    var str: Bool?
    var name: String?
    var udpport: Int?
    var live: Bool?
    var lm: String?
    var lip: String?
    var ws: Int?
    var fxcount: Int?
    var palcount: Int?
    var cpalcount: Int?
    var wifi: WiFiInfo?
    var fs: FSInfo?
    var ndc: Int?
    var arch: String?
    var core: String?
    var freeheap: Int?
    var uptime: Int?
    var brand: String?
    var product: String?
    var mac: String?
    var ip: String?

    var ledCount: Int { leds?.count ?? 0 }
    var hasWhite: Bool { leds?.hasWhite ?? false }
    var hasCCT: Bool { leds?.hasCCT ?? false }
    var matrix: MatrixInfo? { leds?.matrix }
    var is2D: Bool { (matrix?.w ?? 0) > 0 && (matrix?.h ?? 0) > 0 }
}

extension WLEDInfo: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        ver = c.string("ver")
        vid = c.int("vid")
        leds = c.object("leds")
        str = c.bool("str")
        name = c.string("name")
        udpport = c.int("udpport")
        live = c.bool("live")
        lm = c.string("lm")
        lip = c.string("lip")
        ws = c.int("ws")
        fxcount = c.int("fxcount")
        palcount = c.int("palcount")
        cpalcount = c.int("cpalcount")
        wifi = c.object("wifi")
        fs = c.object("fs")
        ndc = c.int("ndc")
        arch = c.string("arch")
        core = c.string("core")
        freeheap = c.int("freeheap")
        uptime = c.int("uptime")
        brand = c.string("brand")
        product = c.string("product")
        mac = c.string("mac")
        ip = c.string("ip")
    }
}

struct LEDInfo: Equatable {
    var count: Int?
    var pwr: Int?
    var fps: Int?
    var maxpwr: Int?
    var maxseg: Int?
    var rgbw: Bool?
    var wv: Int?
    var cct: Int?
    var lc: Int?
    var seglc: [Int]?
    var matrix: MatrixInfo?

    /// Light capabilities. `lc` is a bitmask on 0.13+: 1 = RGB, 2 = white, 4 = CCT.
    var hasWhite: Bool {
        if let lc { return lc & 0b010 != 0 }
        return (rgbw ?? false) || (wv ?? 0) > 0
    }
    var hasCCT: Bool {
        if let lc { return lc & 0b100 != 0 }
        return (cct ?? 0) > 0
    }
    var hasRGB: Bool {
        if let lc { return lc & 0b001 != 0 }
        return true
    }
}

extension LEDInfo: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        count = c.int("count")
        pwr = c.int("pwr")
        fps = c.int("fps")
        maxpwr = c.int("maxpwr")
        maxseg = c.int("maxseg")
        rgbw = c.bool("rgbw")
        wv = c.int("wv")
        cct = c.int("cct")
        lc = c.int("lc")
        seglc = c.ints("seglc")
        matrix = c.object("matrix")
    }
}

struct MatrixInfo: Equatable {
    var w: Int?
    var h: Int?
}

extension MatrixInfo: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        w = c.int("w")
        h = c.int("h")
    }
}

struct WiFiInfo: Equatable {
    var bssid: String?
    var rssi: Int?
    var signal: Int?
    var channel: Int?
}

extension WiFiInfo: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        bssid = c.string("bssid")
        rssi = c.int("rssi")
        signal = c.int("signal")
        channel = c.int("channel")
    }
}

struct FSInfo: Equatable {
    var u: Int?
    var t: Int?
    var pmt: Int?
}

extension FSInfo: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        u = c.int("u")
        t = c.int("t")
        pmt = c.int("pmt")
    }
}

// MARK: - Full /json response

struct WLEDFullResponse: Decodable {
    var state: WLEDState?
    var info: WLEDInfo?
    var effects: [String]?
    var palettes: [String]?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        state = c.object("state")
        info = c.object("info")
        effects = c.object("effects")
        palettes = c.object("palettes")
    }
}

// MARK: - Presets & playlists

struct WLEDPreset: Identifiable, Equatable {
    var id: Int
    var name: String
    var quickLabel: String?
    var playlist: PlaylistDefinition?
    /// The raw JSON of the preset, kept so it can be renamed without
    /// overwriting its content with the current state.
    var raw: Data

    var isPlaylist: Bool { playlist != nil }

    static func parseList(_ data: Data) -> [WLEDPreset] {
        guard let dict = JSON.dict(data) else { return [] }
        var result: [WLEDPreset] = []
        for (key, value) in dict {
            guard let id = Int(key), id > 0, let body = value as? [String: Any], !body.isEmpty else { continue }
            let name = (body["n"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Preset \(id)"
            let ql = (body["ql"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            var playlist: PlaylistDefinition?
            if let pl = body["playlist"] as? [String: Any] {
                playlist = PlaylistDefinition(json: pl)
            }
            result.append(WLEDPreset(id: id, name: name, quickLabel: ql, playlist: playlist, raw: JSON.data(body) ?? Data()))
        }
        return result.sorted { $0.id < $1.id }
    }
}

struct PlaylistDefinition: Equatable {
    struct Entry: Equatable, Identifiable {
        var id = UUID()
        var presetID: Int
        /// Seconds the preset stays on.
        var duration: Double
        /// Transition into this preset, in seconds.
        var transition: Double
    }

    var entries: [Entry] = []
    /// 0 = repeat forever.
    var repeatCount: Int = 0
    /// Preset to load when the playlist ends (0 = none).
    var endPreset: Int = 0
    var shuffle: Bool = false

    init() {}

    init(json: [String: Any]) {
        let ps = (json["ps"] as? [Any])?.compactMap { JSON.int($0) } ?? []
        let durRaw = json["dur"]
        let trRaw = json["transition"]
        func value(_ raw: Any?, at i: Int, fallback: Int) -> Int {
            if let arr = raw as? [Any] {
                if i < arr.count, let v = JSON.int(arr[i]) { return v }
                if let last = arr.last, let v = JSON.int(last) { return v }
                return fallback
            }
            return JSON.int(raw) ?? fallback
        }
        entries = ps.enumerated().map { i, id in
            Entry(presetID: id,
                  duration: Double(value(durRaw, at: i, fallback: 100)) / 10.0,
                  transition: Double(value(trRaw, at: i, fallback: 7)) / 10.0)
        }
        repeatCount = JSON.int(json["repeat"]) ?? 0
        endPreset = JSON.int(json["end"]) ?? 0
        shuffle = JSON.bool(json["r"]) ?? false
    }

    var json: [String: Any] {
        [
            "ps": entries.map { $0.presetID },
            "dur": entries.map { Int(($0.duration * 10).rounded()) },
            "transition": entries.map { Int(($0.transition * 10).rounded()) },
            "repeat": repeatCount,
            "end": endPreset,
            "r": shuffle
        ]
    }
}

// MARK: - Nodes (other WLED devices this one knows about)

struct WLEDNode: Equatable, Identifiable {
    var name: String
    var ip: String
    var type: Int?
    var vid: Int?
    var id: String { ip }

    static func parseList(_ data: Data) -> [WLEDNode] {
        guard let dict = JSON.dict(data), let nodes = dict["nodes"] as? [[String: Any]] else { return [] }
        return nodes.compactMap { n in
            guard let ip = n["ip"] as? String, !ip.isEmpty else { return nil }
            return WLEDNode(name: (n["name"] as? String) ?? ip, ip: ip, type: JSON.int(n["type"]), vid: JSON.int(n["vid"]))
        }
    }
}

// MARK: - Live LED preview frame

struct LiveFrame: Equatable {
    var colors: [RGBW]
    var width: Int?
    var height: Int?

    var is2D: Bool { (width ?? 0) > 0 && (height ?? 0) > 0 }

    /// Parses WLED's binary live-view websocket message:
    /// `'L'`, version, [width, height if version 2], then RGB triplets.
    static func parse(_ data: Data) -> LiveFrame? {
        let bytes = [UInt8](data)
        guard bytes.count >= 2, bytes[0] == 0x4C else { return nil }
        var offset = 2
        var w: Int?
        var h: Int?
        if bytes[1] == 2, bytes.count >= 4 {
            w = Int(bytes[2])
            h = Int(bytes[3])
            offset = 4
        }
        var colors: [RGBW] = []
        colors.reserveCapacity((bytes.count - offset) / 3)
        var i = offset
        while i + 2 < bytes.count {
            colors.append(RGBW(r: Int(bytes[i]), g: Int(bytes[i + 1]), b: Int(bytes[i + 2]), w: 0))
            i += 3
        }
        return LiveFrame(colors: colors, width: w, height: h)
    }
}
