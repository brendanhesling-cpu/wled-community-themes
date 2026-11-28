import Foundation
import SwiftUI

/// An 8-bit RGB(W) color as WLED uses it.
struct RGBW: Equatable, Hashable, Codable {
    var r: Int
    var g: Int
    var b: Int
    var w: Int = 0

    static let black = RGBW(r: 0, g: 0, b: 0)
    static let white = RGBW(r: 255, g: 255, b: 255)

    init(r: Int, g: Int, b: Int, w: Int = 0) {
        self.r = RGBW.clamp(r)
        self.g = RGBW.clamp(g)
        self.b = RGBW.clamp(b)
        self.w = RGBW.clamp(w)
    }

    init(array: [Int]) {
        self.init(r: array.count > 0 ? array[0] : 0,
                  g: array.count > 1 ? array[1] : 0,
                  b: array.count > 2 ? array[2] : 0,
                  w: array.count > 3 ? array[3] : 0)
    }

    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        if s.count == 8 {
            // WLED hex strings are WWRRGGBB.
            self.init(r: Int((v >> 16) & 0xFF), g: Int((v >> 8) & 0xFF), b: Int(v & 0xFF), w: Int((v >> 24) & 0xFF))
        } else {
            self.init(r: Int((v >> 16) & 0xFF), g: Int((v >> 8) & 0xFF), b: Int(v & 0xFF))
        }
    }

    static func clamp(_ v: Int) -> Int { min(255, max(0, v)) }

    func array(includeWhite: Bool) -> [Int] {
        includeWhite ? [r, g, b, w] : [r, g, b]
    }

    var hex: String { String(format: "%02X%02X%02X", r, g, b) }

    /// Color for on-screen display. White channel is blended in as a warm-ish white.
    var color: Color {
        let wf = Double(w) / 255.0
        let rr = min(1, Double(r) / 255.0 + wf * 0.9)
        let gg = min(1, Double(g) / 255.0 + wf * 0.85)
        let bb = min(1, Double(b) / 255.0 + wf * 0.75)
        return Color(red: rr, green: gg, blue: bb)
    }

    var isDark: Bool { luminance < 0.45 }

    var luminance: Double {
        (0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)) / 255.0
    }

    var isBlack: Bool { r == 0 && g == 0 && b == 0 && w == 0 }

    // MARK: HSV

    var hsv: HSV {
        let rf = Double(r) / 255, gf = Double(g) / 255, bf = Double(b) / 255
        let maxV = max(rf, gf, bf), minV = min(rf, gf, bf)
        let delta = maxV - minV
        var h: Double = 0
        if delta > 0 {
            if maxV == rf { h = 60 * ((gf - bf) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxV == gf { h = 60 * ((bf - rf) / delta + 2) }
            else { h = 60 * ((rf - gf) / delta + 4) }
        }
        if h < 0 { h += 360 }
        let s = maxV == 0 ? 0 : delta / maxV
        return HSV(h: h / 360, s: s, v: maxV)
    }

    init(hsv: HSV, w: Int = 0) {
        let h = (hsv.h - floor(hsv.h)) * 6
        let s = min(1, max(0, hsv.s)), v = min(1, max(0, hsv.v))
        let i = Int(h) % 6
        let f = h - floor(h)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        var rf = 0.0, gf = 0.0, bf = 0.0
        switch i {
        case 0: rf = v; gf = t; bf = p
        case 1: rf = q; gf = v; bf = p
        case 2: rf = p; gf = v; bf = t
        case 3: rf = p; gf = q; bf = v
        case 4: rf = t; gf = p; bf = v
        default: rf = v; gf = p; bf = q
        }
        self.init(r: Int((rf * 255).rounded()), g: Int((gf * 255).rounded()), b: Int((bf * 255).rounded()), w: w)
    }

    func rotatedHue(by fraction: Double) -> RGBW {
        var c = hsv
        c.h = (c.h + fraction).truncatingRemainder(dividingBy: 1)
        if c.h < 0 { c.h += 1 }
        return RGBW(hsv: c, w: w)
    }

    func mixed(with other: RGBW, amount t: Double) -> RGBW {
        RGBW(r: Int(Double(r) + (Double(other.r) - Double(r)) * t),
             g: Int(Double(g) + (Double(other.g) - Double(g)) * t),
             b: Int(Double(b) + (Double(other.b) - Double(b)) * t),
             w: Int(Double(w) + (Double(other.w) - Double(w)) * t))
    }

    static func random() -> RGBW {
        RGBW(hsv: HSV(h: Double.random(in: 0..<1), s: Double.random(in: 0.7...1), v: 1))
    }

    /// Approximate RGB for a color temperature in Kelvin (Tanner Helland's fit).
    static func kelvin(_ k: Double) -> RGBW {
        let t = k / 100
        var r: Double, g: Double, b: Double
        if t <= 66 {
            r = 255
            g = 99.4708025861 * log(t) - 161.1195681661
            b = t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307
        } else {
            r = 329.698727446 * pow(t - 60, -0.1332047592)
            g = 288.1221695283 * pow(t - 60, -0.0755148492)
            b = 255
        }
        return RGBW(r: Int(r), g: Int(g), b: Int(b))
    }
}

struct HSV: Equatable {
    /// 0...1
    var h: Double
    /// 0...1
    var s: Double
    /// 0...1
    var v: Double
}

/// Built-in swatches shown under the color wheel.
enum Swatches {
    static let basics: [RGBW] = [
        RGBW(r: 255, g: 0, b: 0), RGBW(r: 255, g: 96, b: 0), RGBW(r: 255, g: 180, b: 0),
        RGBW(r: 255, g: 255, b: 0), RGBW(r: 120, g: 255, b: 0), RGBW(r: 0, g: 255, b: 0),
        RGBW(r: 0, g: 255, b: 140), RGBW(r: 0, g: 255, b: 255), RGBW(r: 0, g: 140, b: 255),
        RGBW(r: 0, g: 0, b: 255), RGBW(r: 120, g: 0, b: 255), RGBW(r: 200, g: 0, b: 255),
        RGBW(r: 255, g: 0, b: 200), RGBW(r: 255, g: 0, b: 90), RGBW(r: 255, g: 255, b: 255),
        RGBW(r: 255, g: 200, b: 120), RGBW(r: 255, g: 160, b: 60), RGBW(r: 0, g: 0, b: 0)
    ]

    static let whites: [(String, RGBW)] = [
        ("Candle", RGBW.kelvin(1900)),
        ("Warm", RGBW.kelvin(2700)),
        ("Soft", RGBW.kelvin(3500)),
        ("Neutral", RGBW.kelvin(4500)),
        ("Daylight", RGBW.kelvin(6000)),
        ("Cool", RGBW.kelvin(8000))
    ]
}

enum ColorHarmony: String, CaseIterable, Identifiable {
    case complementary, analogous, triadic, split, shades

    var id: String { rawValue }

    var title: String {
        switch self {
        case .complementary: return "Complementary"
        case .analogous: return "Analogous"
        case .triadic: return "Triadic"
        case .split: return "Split complementary"
        case .shades: return "Shades"
        }
    }

    var systemImage: String {
        switch self {
        case .complementary: return "circle.lefthalf.filled"
        case .analogous: return "circle.dotted"
        case .triadic: return "triangle"
        case .split: return "arrow.triangle.branch"
        case .shades: return "square.3.layers.3d"
        }
    }

    /// Returns colors for the 2nd and 3rd slot based on a primary color.
    func companions(for base: RGBW) -> [RGBW] {
        switch self {
        case .complementary:
            return [base.rotatedHue(by: 0.5), base.rotatedHue(by: 0.5).mixed(with: .black, amount: 0.5)]
        case .analogous:
            return [base.rotatedHue(by: 1.0 / 12), base.rotatedHue(by: -1.0 / 12)]
        case .triadic:
            return [base.rotatedHue(by: 1.0 / 3), base.rotatedHue(by: 2.0 / 3)]
        case .split:
            return [base.rotatedHue(by: 5.0 / 12), base.rotatedHue(by: 7.0 / 12)]
        case .shades:
            return [base.mixed(with: .black, amount: 0.45), base.mixed(with: .white, amount: 0.45)]
        }
    }
}
