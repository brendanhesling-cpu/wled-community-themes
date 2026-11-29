import SwiftUI
import UIKit

/// Keys for every user preference (stored with @AppStorage).
enum SettingKey {
    static let appearance = "appearance"          // 0 system, 1 light, 2 dark
    static let accent = "accent"                  // AccentChoice raw value
    static let haptics = "haptics"
    static let liveSliders = "liveSliders"
    static let applyEffectDefaults = "applyEffectDefaults"
    static let showLivePreview = "showLivePreview"
    static let keepAwake = "keepAwake"
    static let ambientGlow = "ambientGlow"
    static let brightnessAsPercent = "brightnessAsPercent"
    static let effectLayout = "effectLayout"      // 0 grid, 1 list
    static let showEffectFlags = "showEffectFlags"
    static let sliderSendInterval = "sliderSendInterval" // milliseconds
    static let confirmPowerAll = "confirmPowerAll"
    static let hideReserved = "hideReserved"
    static let shakeToShuffle = "shakeToShuffle"
}

enum AppSettings {
    static func register() {
        UserDefaults.standard.register(defaults: [
            SettingKey.appearance: 0,
            SettingKey.accent: AccentChoice.followLight.rawValue,
            SettingKey.haptics: true,
            SettingKey.liveSliders: true,
            SettingKey.applyEffectDefaults: true,
            SettingKey.showLivePreview: true,
            SettingKey.keepAwake: false,
            SettingKey.ambientGlow: true,
            SettingKey.brightnessAsPercent: true,
            SettingKey.effectLayout: 0,
            SettingKey.showEffectFlags: true,
            SettingKey.sliderSendInterval: 80,
            SettingKey.confirmPowerAll: false,
            SettingKey.hideReserved: true,
            SettingKey.shakeToShuffle: true
        ])
    }

    static var haptics: Bool { UserDefaults.standard.bool(forKey: SettingKey.haptics) }
    static var liveSliders: Bool { UserDefaults.standard.bool(forKey: SettingKey.liveSliders) }
    static var applyEffectDefaults: Bool { UserDefaults.standard.bool(forKey: SettingKey.applyEffectDefaults) }
    static var sliderInterval: TimeInterval {
        let ms = UserDefaults.standard.integer(forKey: SettingKey.sliderSendInterval)
        return Double(max(30, min(500, ms == 0 ? 80 : ms))) / 1000.0
    }

    static func formatBrightness(_ bri: Int) -> String {
        if UserDefaults.standard.bool(forKey: SettingKey.brightnessAsPercent) {
            return "\(Int((Double(bri) / 255.0 * 100).rounded()))%"
        }
        return "\(bri)"
    }
}

enum AccentChoice: String, CaseIterable, Identifiable {
    case followLight, pink, violet, indigo, blue, teal, mint, green, amber, orange, red, graphite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .followLight: return "Follow light"
        case .pink: return "Pink"
        case .violet: return "Violet"
        case .indigo: return "Indigo"
        case .blue: return "Blue"
        case .teal: return "Teal"
        case .mint: return "Mint"
        case .green: return "Green"
        case .amber: return "Amber"
        case .orange: return "Orange"
        case .red: return "Red"
        case .graphite: return "Graphite"
        }
    }

    /// For `.followLight` the caller passes the light's current color.
    func color(light: RGBW?) -> Color {
        switch self {
        case .followLight:
            guard let light, !light.isBlack else { return Color(red: 1, green: 0.27, blue: 0.55) }
            // Keep the hue but make sure it's vivid enough to read as a tint.
            var hsv = light.hsv
            hsv.s = max(0.55, hsv.s)
            hsv.v = 1
            if light.hsv.s < 0.12 { return Color(red: 1, green: 0.62, blue: 0.25) }
            return RGBW(hsv: hsv).color
        case .pink: return Color(red: 1, green: 0.27, blue: 0.55)
        case .violet: return Color(red: 0.62, green: 0.36, blue: 1)
        case .indigo: return .indigo
        case .blue: return .blue
        case .teal: return .teal
        case .mint: return .mint
        case .green: return .green
        case .amber: return Color(red: 1, green: 0.72, blue: 0.1)
        case .orange: return .orange
        case .red: return .red
        case .graphite: return .gray
        }
    }
}

enum Haptics {
    static func tap() {
        guard AppSettings.haptics else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func soft() {
        guard AppSettings.haptics else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
    }

    static func rigid() {
        guard AppSettings.haptics else { return }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    static func selection() {
        guard AppSettings.haptics else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        guard AppSettings.haptics else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        guard AppSettings.haptics else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
