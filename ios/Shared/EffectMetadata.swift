import Foundation
import SwiftUI

/// Describes which controls an effect uses, parsed from WLED's `/json/fxdata`.
///
/// Format: `<sliders & options>;<colors>;<palette>;<flags>;<defaults>`
/// e.g. `"Speed,Intensity,,,,Overlay;!,!;!;1v;sx=24,pal=50"`
struct EffectMeta: Equatable {
    struct Control: Equatable, Identifiable {
        var key: String
        var label: String
        var id: String { key }
    }

    var sliders: [Control]
    var toggles: [Control]
    /// Three entries, `nil` means the effect doesn't use that color slot.
    var colorSlots: [String?]
    var usesPalette: Bool
    var is1D: Bool
    var is2D: Bool
    var volumeReactive: Bool
    var frequencyReactive: Bool
    var defaults: [String: Int]

    var isAudioReactive: Bool { volumeReactive || frequencyReactive }

    static let sliderKeys = ["sx", "ix", "c1", "c2", "c3"]
    static let toggleKeys = ["o1", "o2", "o3"]
    static let defaultSliderLabels = ["Speed", "Intensity", "Custom 1", "Custom 2", "Custom 3"]
    static let defaultToggleLabels = ["Option 1", "Option 2", "Option 3"]
    static let defaultColorLabels = ["Primary", "Background", "Accent"]

    /// Used when a device doesn't report metadata (very old firmware).
    static let fallback = EffectMeta(
        sliders: [Control(key: "sx", label: "Speed"), Control(key: "ix", label: "Intensity")],
        toggles: [],
        colorSlots: defaultColorLabels,
        usesPalette: true,
        is1D: true, is2D: false, volumeReactive: false, frequencyReactive: false,
        defaults: [:]
    )

    static let solid = EffectMeta(
        sliders: [], toggles: [], colorSlots: defaultColorLabels, usesPalette: false,
        is1D: true, is2D: false, volumeReactive: false, frequencyReactive: false, defaults: [:]
    )

    static func parse(_ raw: String, effectID: Int) -> EffectMeta {
        if raw.isEmpty { return effectID == 0 ? .solid : .fallback }
        let parts = raw.components(separatedBy: ";")

        // 1. Sliders and checkboxes
        var sliders: [Control] = []
        var toggles: [Control] = []
        if let first = parts.first, !first.isEmpty {
            let items = first.components(separatedBy: ",")
            for (i, item) in items.enumerated() {
                let trimmed = item.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                if i < 5 {
                    let label = trimmed == "!" ? defaultSliderLabels[i] : trimmed
                    sliders.append(Control(key: sliderKeys[i], label: label))
                } else if i < 8 {
                    let label = trimmed == "!" ? defaultToggleLabels[i - 5] : trimmed
                    toggles.append(Control(key: toggleKeys[i - 5], label: label))
                }
            }
        }

        // 2. Colors
        var colors: [String?] = [nil, nil, nil]
        if parts.count > 1 {
            let items = parts[1].components(separatedBy: ",")
            if parts[1].isEmpty {
                colors = [nil, nil, nil]
            } else {
                for (i, item) in items.prefix(3).enumerated() {
                    let t = item.trimmingCharacters(in: .whitespaces)
                    if t.isEmpty { continue }
                    colors[i] = t == "!" ? defaultColorLabels[i] : t
                }
            }
        }

        // 3. Palette (like WLED's own UI: only shown when the effect lists it)
        var usesPalette = false
        if parts.count > 2 {
            usesPalette = !parts[2].trimmingCharacters(in: .whitespaces).isEmpty
        }

        // 4. Flags
        var is1D = true, is2D = false, vol = false, freq = false
        if parts.count > 3 {
            let f = parts[3]
            if !f.isEmpty {
                is2D = f.contains("2")
                is1D = f.contains("1") || !is2D
                vol = f.contains("v")
                freq = f.contains("f")
            }
        }

        // 5. Defaults
        var defaults: [String: Int] = [:]
        if parts.count > 4 {
            for pair in parts[4].components(separatedBy: ",") {
                let kv = pair.components(separatedBy: "=")
                if kv.count == 2, let v = Int(kv[1].trimmingCharacters(in: .whitespaces)) {
                    defaults[kv[0].trimmingCharacters(in: .whitespaces)] = v
                }
            }
        }

        return EffectMeta(sliders: sliders, toggles: toggles, colorSlots: colors, usesPalette: usesPalette,
                          is1D: is1D, is2D: is2D, volumeReactive: vol, frequencyReactive: freq, defaults: defaults)
    }
}

struct EffectItem: Identifiable, Equatable, Hashable {
    var id: Int
    var name: String
    var meta: EffectMeta

    static func == (a: EffectItem, b: EffectItem) -> Bool { a.id == b.id && a.name == b.name }
    func hash(into h: inout Hasher) { h.combine(id); h.combine(name) }

    /// WLED keeps placeholder names for removed effects.
    static func isPlaceholder(_ name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty || n == "RSVD" || n == "-" || n == "Reserved"
    }
}

// MARK: - Palettes

struct PaletteGradient: Equatable {
    enum Stop: Equatable {
        case rgb(position: Double, color: RGBW)
        /// Uses one of the segment's color slots (0...2).
        case slot(position: Double, index: Int)

        var position: Double {
            switch self {
            case .rgb(let p, _): return p
            case .slot(let p, _): return p
            }
        }
    }

    var stops: [Stop]
    var isRandom: Bool = false

    func gradient(slots: [RGBW]) -> Gradient {
        if isRandom {
            return Gradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink])
        }
        guard !stops.isEmpty else { return Gradient(colors: [.gray, .gray]) }
        var result: [Gradient.Stop] = stops.map { stop in
            switch stop {
            case .rgb(let p, let c):
                return Gradient.Stop(color: c.color, location: p)
            case .slot(let p, let i):
                let c = i < slots.count ? slots[i] : .white
                return Gradient.Stop(color: c.color, location: p)
            }
        }
        if result.count == 1 {
            result.append(Gradient.Stop(color: result[0].color, location: 1))
        }
        return Gradient(stops: result)
    }

    /// Parses one entry of `/json/palx` (`"p": {"12": [...]}`).
    static func parse(_ any: Any) -> PaletteGradient? {
        if let s = any as? String {
            return s == "r" ? PaletteGradient(stops: [], isRandom: true) : nil
        }
        guard let arr = any as? [Any], !arr.isEmpty else { return nil }
        var stops: [Stop] = []
        let n = arr.count
        for (i, el) in arr.enumerated() {
            let evenPos = n > 1 ? Double(i) / Double(n - 1) : 0
            if let rgb = el as? [Any] {
                let v = rgb.compactMap { JSON.int($0) }
                if v.count >= 4 {
                    stops.append(.rgb(position: Double(v[0]) / 255.0, color: RGBW(r: v[1], g: v[2], b: v[3])))
                } else if v.count == 3 {
                    stops.append(.rgb(position: evenPos, color: RGBW(r: v[0], g: v[1], b: v[2])))
                }
            } else if let s = el as? String {
                switch s {
                case "c1": stops.append(.slot(position: evenPos, index: 0))
                case "c2": stops.append(.slot(position: evenPos, index: 1))
                case "c3": stops.append(.slot(position: evenPos, index: 2))
                case "r": return PaletteGradient(stops: [], isRandom: true)
                default:
                    if let c = RGBW(hex: s) { stops.append(.rgb(position: evenPos, color: c)) }
                }
            }
        }
        return stops.isEmpty ? nil : PaletteGradient(stops: stops.sorted { $0.position < $1.position })
    }
}

struct PaletteItem: Identifiable, Equatable, Hashable {
    var id: Int
    var name: String
    var gradient: PaletteGradient?

    static func == (a: PaletteItem, b: PaletteItem) -> Bool {
        a.id == b.id && a.name == b.name && a.gradient == b.gradient
    }
    func hash(into h: inout Hasher) { h.combine(id); h.combine(name) }

    /// Custom palettes uploaded to the device have IDs counting down from 255.
    var isCustom: Bool { id >= 200 }
}
