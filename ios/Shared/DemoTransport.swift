import Foundation

/// A pretend WLED controller that lives inside the app. It answers the same
/// API calls as a real device, so every screen can be explored (and tested)
/// without any hardware.
final class DemoTransport: WLEDTransport {
    static let shared = DemoTransport()

    let host = "demo.local"
    let isDemo = true

    private let lock = NSLock()
    private var state: [String: Any]
    private var presets: [String: Any]
    private let ledCount = 150
    private let bootDate = Date().addingTimeInterval(-86_400 * 3 - 3_723)

    private init() {
        state = DemoTransport.initialState()
        presets = DemoTransport.initialPresets()
    }

    // MARK: Transport

    func get(_ path: String) async throws -> Data {
        try await Task.sleep(nanoseconds: 60_000_000)
        return locked { () -> Data in
            let route = path.components(separatedBy: "?").first ?? path
            switch route {
            case "/json":
                let full: [String: Any] = ["state": state, "info": info(), "effects": DemoData.effectNames, "palettes": DemoData.paletteNames]
                return JSON.data(full) ?? Data()
            case "/json/si":
                let si: [String: Any] = ["state": state, "info": info()]
                return JSON.data(si) ?? Data()
            case "/json/state":
                return JSON.data(state) ?? Data()
            case "/json/info":
                return JSON.data(info()) ?? Data()
            case "/json/eff":
                return JSON.data(DemoData.effectNames) ?? Data()
            case "/json/pal":
                return JSON.data(DemoData.paletteNames) ?? Data()
            case "/json/fxdata":
                return JSON.data(DemoData.effectData) ?? Data()
            case "/json/palx":
                var gradients = DemoData.paletteGradients
                for (slot, stops) in customPalettes { gradients[String(255 - slot)] = stops }
                let palx: [String: Any] = ["m": 0, "p": gradients]
                return JSON.data(palx) ?? Data()
            case "/cfg.json":
                let cfg: [String: Any] = ["id": ["name": "Demo Light"], "hw": ["led": ["total": ledCount]]]
                return JSON.data(cfg) ?? Data()
            case "/presets.json":
                var all: [String: Any] = ["0": [String: Any]()]
                for (k, v) in presets { all[k] = v }
                return JSON.data(all) ?? Data()
            case "/json/nodes":
                let node: [String: Any] = ["name": "Demo Desk", "type": 32, "ip": "demo.local", "age": 0, "vid": 2_410_000]
                return JSON.data(["nodes": [node]]) ?? Data()
            default:
                return Data("{}".utf8)
            }
        }
    }

    func post(_ path: String, body: Data) async throws -> Data {
        try await Task.sleep(nanoseconds: 40_000_000)
        guard let patch = JSON.dict(body) else { return Data("{\"success\":false}".utf8) }
        return locked { () -> Data in
            apply(patch)
            if JSON.bool(patch["v"]) == true {
                return JSON.data(state) ?? Data()
            }
            return Data("{\"success\":true}".utf8)
        }
    }

    func upload(filename: String, data: Data) async throws {
        try await Task.sleep(nanoseconds: 80_000_000)
        locked {
            if filename == "presets.json", let dict = JSON.dict(data) {
                var restored: [String: Any] = [:]
                for (k, v) in dict where k != "0" { restored[k] = v }
                presets = restored
            } else if filename.hasPrefix("palette"), let dict = JSON.dict(data), let arr = dict["palette"] as? [Any] {
                let slot = Int(filename.dropFirst("palette".count).prefix(while: { $0.isNumber })) ?? 0
                var stops: [[Int]] = []
                var i = 0
                while i + 1 < arr.count {
                    if let pos = JSON.int(arr[i]), let hex = arr[i + 1] as? String, let c = RGBW(hex: hex) {
                        stops.append([pos, c.r, c.g, c.b])
                    }
                    i += 2
                }
                customPalettes[slot] = stops
            }
        }
    }

    /// Custom palettes "uploaded" to the demo light, by slot.
    private var customPalettes: [Int: [[Int]]] = [:]

    /// The current demo state (for the in-app live preview renderer).
    func snapshot() -> [String: Any] { locked { state } }

    // MARK: Internals

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private func info() -> [String: Any] {
        let on = JSON.bool(state["on"]) ?? false
        let bri = JSON.int(state["bri"]) ?? 0
        let power = on ? 120 + Int(Double(bri) / 255.0 * 3_800) : 0
        return [
            "ver": "0.15.1",
            "vid": 2_412_040,
            "leds": [
                "count": ledCount, "pwr": power, "fps": on ? 42 : 0, "maxpwr": 5_000, "maxseg": 32,
                "lc": 3, "seglc": [3, 3], "rgbw": true, "wv": 1, "cct": 0
            ] as [String: Any],
            "str": false,
            "name": "Demo Light",
            "udpport": 21_324,
            "live": false,
            "lm": "",
            "lip": "",
            "ws": 1,
            "fxcount": DemoData.effectNames.count,
            "palcount": DemoData.paletteNames.count,
            "cpalcount": customPalettes.keys.max().map { $0 + 1 } ?? 0,
            "wifi": ["bssid": "AA:BB:CC:DD:EE:FF", "rssi": -54, "signal": 92, "channel": 6] as [String: Any],
            "fs": ["u": 18, "t": 983, "pmt": 1_732_000_000] as [String: Any],
            "ndc": 1,
            "arch": "esp32",
            "core": "v4.4.7",
            "freeheap": 164_212,
            "uptime": Int(Date().timeIntervalSince(bootDate)),
            "brand": "WLED",
            "product": "FOSS",
            "mac": "a1b2c3d4e5f6",
            "ip": "demo.local"
        ]
    }

    private func segments() -> [[String: Any]] {
        (state["seg"] as? [[String: Any]]) ?? []
    }

    private func apply(_ patch: [String: Any]) {
        if let ps = JSON.int(patch["ps"]), ps > 0, let preset = presets[String(ps)] as? [String: Any] {
            var p = preset
            p.removeValue(forKey: "n")
            p.removeValue(forKey: "ql")
            if p["playlist"] == nil { apply(p) }
            state["ps"] = ps
        }
        for (key, value) in patch {
            switch key {
            case "on":
                if let s = value as? String, s == "t" {
                    state["on"] = !(JSON.bool(state["on"]) ?? false)
                } else if let b = JSON.bool(value) {
                    state["on"] = b
                }
            case "bri", "transition", "mainseg", "lor":
                if let v = JSON.int(value) { state[key] = v }
                if key == "bri" { state["ps"] = -1 }
            case "nl", "udpn":
                var current = (state[key] as? [String: Any]) ?? [:]
                if let d = value as? [String: Any] { for (k, v) in d { current[k] = v } }
                state[key] = current
            case "seg":
                applySegments(value)
                state["ps"] = -1
            case "psave":
                guard let id = JSON.int(value), id > 0 else { break }
                var entry: [String: Any]
                if JSON.bool(patch["o"]) == true {
                    entry = patch
                    for k in ["psave", "o", "v", "ib", "sb", "sc"] { entry.removeValue(forKey: k) }
                } else {
                    entry = state
                    for k in ["ps", "pl", "nl", "udpn", "lor", "transition"] { entry.removeValue(forKey: k) }
                    if JSON.bool(patch["ib"]) == false { entry.removeValue(forKey: "bri") }
                }
                entry["n"] = (patch["n"] as? String) ?? "Preset \(id)"
                if let ql = patch["ql"] as? String, !ql.isEmpty { entry["ql"] = ql }
                presets[String(id)] = entry
            case "pdel":
                if let id = JSON.int(value) { presets.removeValue(forKey: String(id)) }
            default:
                break
            }
        }
    }

    private func applySegments(_ value: Any) {
        var list = segments()
        let patches: [[String: Any]]
        if let arr = value as? [[String: Any]] { patches = arr }
        else if let one = value as? [String: Any] { patches = [one] }
        else { return }

        for p in patches {
            var targets: [Int] = []
            if let id = JSON.int(p["id"]) {
                if let i = list.firstIndex(where: { JSON.int($0["id"]) == id }) {
                    targets = [i]
                } else if let start = JSON.int(p["start"]), let stop = JSON.int(p["stop"]), stop > start {
                    var fresh = DemoTransport.segment(id: id, start: start, stop: stop, fx: 0, pal: 0, col: [[255, 160, 40, 0], [0, 0, 0, 0], [0, 0, 0, 0]])
                    fresh["sel"] = false
                    list.append(fresh)
                    list.sort { (JSON.int($0["id"]) ?? 0) < (JSON.int($1["id"]) ?? 0) }
                    continue
                }
            } else {
                targets = list.indices.filter { JSON.bool(list[$0]["sel"]) == true }
            }
            for i in targets {
                if let stop = JSON.int(p["stop"]), stop == 0, p["start"] == nil {
                    list[i]["__delete"] = true
                    continue
                }
                for (k, v) in p where k != "id" {
                    if k == "col", let cols = v as? [Any] {
                        var current = (list[i]["col"] as? [[Int]]) ?? [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]]
                        for (ci, c) in cols.prefix(3).enumerated() {
                            if let rgb = c as? [Any], !rgb.isEmpty {
                                var v = rgb.compactMap { JSON.int($0) }
                                while v.count < 4 { v.append(0) }
                                current[ci] = v
                            }
                        }
                        list[i]["col"] = current
                    } else if k == "fxdef" {
                        continue
                    } else {
                        list[i][k] = v
                    }
                }
                if JSON.bool(p["fxdef"]) == true, let fx = JSON.int(p["fx"]), fx < DemoData.effectData.count {
                    let meta = EffectMeta.parse(DemoData.effectData[fx], effectID: fx)
                    for (k, v) in meta.defaults { list[i][k] = v }
                }
                if let s = JSON.int(list[i]["start"]), let e = JSON.int(list[i]["stop"]) {
                    list[i]["len"] = max(0, e - s)
                }
            }
        }
        list.removeAll { JSON.bool($0["__delete"]) == true }
        state["seg"] = list
    }

    // MARK: Seed data

    private static func segment(id: Int, start: Int, stop: Int, fx: Int, pal: Int, col: [[Int]], name: String? = nil) -> [String: Any] {
        var s: [String: Any] = [
            "id": id, "start": start, "stop": stop, "len": stop - start,
            "grp": 1, "spc": 0, "of": 0, "on": true, "frz": false, "bri": 255, "cct": 127, "set": 0,
            "col": col, "fx": fx, "sx": 128, "ix": 128, "pal": pal,
            "c1": 128, "c2": 128, "c3": 16, "sel": id == 0, "rev": false, "mi": false,
            "o1": false, "o2": false, "o3": false, "si": 0, "m12": 0
        ]
        if let name { s["n"] = name }
        return s
    }

    private static func initialState() -> [String: Any] {
        [
            "on": true,
            "bri": 168,
            "transition": 7,
            "ps": 1,
            "pl": -1,
            "nl": ["on": false, "dur": 30, "mode": 1, "tbri": 0, "rem": -1] as [String: Any],
            "udpn": ["send": false, "recv": true, "sgrp": 1, "rgrp": 1] as [String: Any],
            "lor": 0,
            "mainseg": 0,
            "seg": [
                segment(id: 0, start: 0, stop: 100, fx: 9, pal: 11, col: [[255, 60, 140, 0], [20, 0, 80, 0], [0, 200, 255, 0]], name: "Desk"),
                segment(id: 1, start: 100, stop: 150, fx: 0, pal: 0, col: [[255, 150, 50, 40], [0, 0, 0, 0], [0, 0, 0, 0]], name: "Shelf")
            ]
        ]
    }

    private static func initialPresets() -> [String: Any] {
        [
            "1": ["n": "Neon Night", "ql": "🌃", "on": true, "bri": 168,
                  "seg": [["id": 0, "fx": 9, "pal": 11, "col": [[255, 60, 140, 0], [20, 0, 80, 0], [0, 200, 255, 0]]] as [String: Any]]] as [String: Any],
            "2": ["n": "Cozy", "ql": "🕯️", "on": true, "bri": 90,
                  "seg": [["id": 0, "fx": 0, "col": [[255, 120, 30, 80], [0, 0, 0, 0], [0, 0, 0, 0]]] as [String: Any]]] as [String: Any],
            "3": ["n": "Ocean", "ql": "🌊", "on": true, "bri": 200,
                  "seg": [["id": 0, "fx": 23, "pal": 9, "sx": 90] as [String: Any]]] as [String: Any],
            "4": ["n": "Fireplace", "ql": "🔥", "on": true, "bri": 180,
                  "seg": [["id": 0, "fx": 20, "pal": 30] as [String: Any]]] as [String: Any],
            "5": ["n": "Party", "ql": "🎉", "on": true, "bri": 255,
                  "seg": [["id": 0, "fx": 8, "pal": 6, "sx": 200] as [String: Any]]] as [String: Any],
            "10": ["n": "Evening cycle", "ql": "🔁",
                   "playlist": ["ps": [1, 3, 4], "dur": [600, 600, 900], "transition": [20, 20, 20], "repeat": 0, "end": 2, "r": false] as [String: Any]] as [String: Any]
        ]
    }
}

/// Effect and palette catalogue used by the demo light. Names and metadata
/// follow the format of WLED's own API.
enum DemoData {
    static let effects: [(String, String)] = [
        ("Solid", ""),
        ("Blink", "!,Duty cycle;!,!;!;01"),
        ("Breathe", "!;!,!;!;01"),
        ("Wipe", "!,!;!,!;!"),
        ("Wipe Random", "!;;!"),
        ("Random Colors", "!,Fade time;;!;01"),
        ("Sweep", "!,!;!,!;!"),
        ("Dynamic", "!,!,,,,Smooth;;!"),
        ("Colorloop", "!,Saturation;;!;01"),
        ("Rainbow", "!,Size;;!"),
        ("Scan", "!,# of dots,,,,,Overlay;!,!,!;!"),
        ("Scan Dual", "!,# of dots,,,,,Overlay;!,!,!;!"),
        ("Fade", "!;!,!;!;01"),
        ("Theater", "!,Gap size;!,!;!"),
        ("Theater Rainbow", "!,Gap size;,!;!"),
        ("Running", "!,Wave width;!,!;!"),
        ("Saw", "!,Width;!,!;!"),
        ("Twinkle", "!,!;!,!;!;;m12=0"),
        ("Dissolve", "Repeat speed,Dissolve speed,,,,Random;!,!;!"),
        ("Sparkle", "!,,,,,,Overlay;!,!;!;;m12=0"),
        ("Fire 2012", "Cooling,Spark rate,,,,Boost;;!;1;sx=64,ix=160,m12=1"),
        ("Colorwaves", "!,Hue;!;!"),
        ("BPM", "!;!;!;;sx=64"),
        ("Pacifica", "!,Angle;;!;;pal=9"),
        ("Meteor", "!,Trail,,,,Gradient,,Smooth;;!;1"),
        ("Ripple", "!,Wave #,,,,,Overlay;,!;!;12"),
        ("Twinklefox", "!,Twinkle rate,,,,Cool;!,!;!"),
        ("Lighthouse", "!,Fade rate;!,!;!"),
        ("Fireworks", "!,Frequency;!,!;!;12;ix=192,pal=11"),
        ("Rain", "!,Spawning rate;!,!;!;12;ix=128,pal=0"),
        ("Aurora", "!,!;;!;;sx=24,pal=27"),
        ("Plasma", "Phase,!;!;!"),
        ("Heartbeat", "!,!;!,!;;01;m12=1"),
        ("Sunrise", "Time [min],Width;;!;;sx=60"),
        ("Candle", "!,!;!,!;!;01;sx=96,ix=224,pal=0"),
        ("Bouncing Balls", "Gravity,# of balls,,,,,Overlay;!,!,!;!;1;m12=1"),
        ("Matrix", "!,Spawning rate,Trail,,,Custom color;Spawn,Trail;;2"),
        ("Black Hole", "Fade rate,Outer Y freq.,Outer X freq.,Inner X freq.,Inner Y freq.,Solid;;;2;pal=11"),
        ("DNA", "Scroll speed,Blur;;!;2"),
        ("Metaballs", "!;;!;2"),
        ("Gravimeter", "Rate of fall,Sensitivity;,!;!;1v;ix=128,m12=2,si=0"),
        ("Juggles", "!,# of balls;!,!;!;01v;m12=0,si=0"),
        ("Freqwave", "Speed,Sound effect,Low bin,High bin,Pre-amp;;;01f;m12=2,si=0"),
        ("Waterfall", "!,Adjust color,Select bin,Volume (min);!,!;!;01f;c1=8,m12=2,si=0"),
        ("Noise Fire", "!,!;;;01v;m12=2,si=0")
    ]

    static var effectNames: [String] { effects.map { $0.0 } }
    static var effectData: [String] { effects.map { $0.1 } }

    static let palettes: [(String, Any)] = [
        ("Default", ["c1"]),
        ("* Random Cycle", "r"),
        ("* Color 1", ["c1"]),
        ("* Colors 1&2", ["c1", "c1", "c2", "c2"]),
        ("* Color Gradient", ["c3", "c2", "c1"]),
        ("* Colors Only", ["c1", "c1", "c1", "c1", "c1", "c2", "c2", "c2", "c2", "c2", "c3", "c3", "c3", "c3", "c3", "c1"]),
        ("Party", [[0, 85, 0, 171], [42, 132, 0, 124], [85, 181, 0, 75], [127, 229, 0, 27], [170, 232, 23, 0], [212, 171, 87, 0], [255, 85, 0, 171]]),
        ("Cloud", [[0, 0, 0, 255], [127, 135, 206, 235], [255, 255, 255, 255]]),
        ("Lava", [[0, 0, 0, 0], [46, 128, 0, 0], [96, 255, 0, 0], [140, 255, 128, 0], [200, 255, 255, 0], [255, 255, 255, 255]]),
        ("Ocean", [[0, 25, 25, 112], [64, 0, 0, 205], [128, 0, 128, 128], [192, 0, 255, 255], [255, 127, 255, 212]]),
        ("Forest", [[0, 0, 100, 0], [85, 34, 139, 34], [170, 85, 107, 47], [255, 154, 205, 50]]),
        ("Rainbow", [[0, 255, 0, 0], [42, 255, 165, 0], [85, 255, 255, 0], [127, 0, 255, 0], [170, 0, 0, 255], [212, 75, 0, 130], [255, 255, 0, 0]]),
        ("Rainbow Bands", [[0, 255, 0, 0], [32, 0, 0, 0], [64, 255, 255, 0], [96, 0, 0, 0], [128, 0, 255, 0], [160, 0, 0, 0], [192, 0, 0, 255], [224, 0, 0, 0], [255, 255, 0, 255]]),
        ("Sunset", [[0, 120, 0, 0], [22, 179, 22, 0], [51, 255, 104, 0], [85, 167, 22, 18], [135, 100, 0, 103], [198, 16, 0, 130], [255, 0, 0, 160]]),
        ("Rivendell", [[0, 1, 14, 5], [101, 16, 36, 14], [165, 56, 68, 30], [242, 150, 156, 99], [255, 150, 156, 99]]),
        ("Breeze", [[0, 1, 6, 7], [89, 1, 99, 111], [153, 144, 209, 255], [255, 0, 73, 82]]),
        ("Red & Blue", [[0, 255, 0, 0], [127, 0, 0, 255], [255, 255, 0, 0]]),
        ("Yellowout", [[0, 255, 255, 0], [255, 40, 20, 0]]),
        ("Analogous", [[0, 3, 0, 255], [63, 23, 0, 255], [127, 67, 0, 255], [191, 142, 0, 45], [255, 255, 0, 0]]),
        ("Splash", [[0, 126, 11, 255], [127, 197, 1, 22], [175, 210, 157, 172], [221, 157, 3, 112], [255, 157, 3, 112]]),
        ("Pastel", [[0, 10, 62, 123], [36, 56, 130, 103], [87, 153, 225, 85], [100, 199, 217, 68], [107, 255, 207, 54], [115, 247, 152, 57], [120, 239, 107, 61], [128, 247, 152, 57], [180, 255, 207, 54], [255, 255, 227, 48]]),
        ("Beach", [[0, 255, 252, 214], [12, 255, 252, 214], [26, 255, 214, 101], [76, 255, 185, 5], [130, 0, 111, 135], [255, 0, 54, 74]]),
        ("Vintage", [[0, 4, 1, 1], [51, 16, 0, 1], [76, 97, 104, 3], [101, 255, 131, 19], [127, 67, 9, 4], [153, 16, 0, 1], [229, 4, 1, 1], [255, 4, 1, 1]]),
        ("Icefire", [[0, 0, 0, 0], [59, 0, 51, 128], [119, 0, 120, 255], [149, 128, 255, 255], [180, 255, 255, 255], [217, 255, 128, 0], [255, 255, 0, 0]]),
        ("Magenta", [[0, 0, 0, 0], [42, 0, 0, 255], [84, 0, 0, 255], [127, 255, 0, 255], [170, 255, 0, 255], [212, 255, 255, 255], [255, 255, 255, 255]]),
        ("Orange & Teal", [[0, 0, 150, 92], [55, 0, 150, 92], [200, 255, 72, 0], [255, 255, 72, 0]]),
        ("Sakura", [[0, 196, 19, 10], [65, 255, 69, 45], [130, 223, 45, 72], [195, 255, 82, 103], [255, 223, 13, 17]]),
        ("Aurora", [[0, 1, 5, 45], [64, 0, 200, 23], [128, 0, 255, 0], [170, 0, 243, 45], [200, 0, 135, 7], [255, 1, 5, 45]]),
        ("Temperature", [[0, 1, 27, 105], [14, 1, 40, 127], [28, 1, 70, 168], [42, 1, 92, 197], [56, 1, 119, 221], [70, 3, 130, 151], [84, 23, 156, 149], [99, 67, 182, 112], [113, 121, 201, 52], [127, 142, 203, 11], [141, 224, 223, 1], [155, 252, 187, 2], [170, 247, 147, 1], [184, 237, 87, 1], [198, 229, 43, 1], [227, 171, 2, 2], [241, 151, 2, 2], [255, 128, 3, 3]]),
        ("Candy", [[0, 229, 227, 1], [15, 227, 101, 3], [142, 40, 1, 80], [198, 17, 1, 79], [255, 0, 0, 45]]),
        ("Fire", [[0, 0, 0, 0], [46, 77, 0, 0], [96, 177, 0, 0], [108, 196, 38, 9], [119, 215, 76, 19], [146, 235, 115, 29], [174, 255, 153, 41], [188, 255, 178, 41], [202, 255, 204, 41], [218, 255, 230, 41], [234, 255, 255, 41], [244, 255, 255, 143], [255, 255, 255, 255]])
    ]

    static var paletteNames: [String] { palettes.map { $0.0 } }

    static var paletteGradients: [String: Any] {
        var d: [String: Any] = [:]
        for (i, p) in palettes.enumerated() { d[String(i)] = p.1 }
        return d
    }
}
