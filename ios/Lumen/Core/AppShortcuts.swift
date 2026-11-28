import AppIntents

/// Phrases Siri and Spotlight understand out of the box.
struct LumenShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TogglePowerIntent(),
            phrases: [
                "Toggle \(\.$device) in \(.applicationName)",
                "Toggle my lights in \(.applicationName)",
                "Switch \(\.$device) with \(.applicationName)"
            ],
            shortTitle: "Toggle Light",
            systemImageName: "lightbulb.fill"
        )
        AppShortcut(
            intent: SetBrightnessIntent(),
            phrases: [
                "Set \(\.$device) brightness in \(.applicationName)",
                "Change brightness in \(.applicationName)"
            ],
            shortTitle: "Set Brightness",
            systemImageName: "sun.max.fill"
        )
        AppShortcut(
            intent: SetColorIntent(),
            phrases: [
                "Set \(\.$device) color in \(.applicationName)",
                "Change light color in \(.applicationName)"
            ],
            shortTitle: "Set Color",
            systemImageName: "paintpalette.fill"
        )
        AppShortcut(
            intent: LoadPresetIntent(),
            phrases: [
                "Load a preset in \(.applicationName)",
                "Load a preset on \(\.$device) in \(.applicationName)"
            ],
            shortTitle: "Load Preset",
            systemImageName: "square.stack.3d.up.fill"
        )
        AppShortcut(
            intent: StartNightlightIntent(),
            phrases: [
                "Start the sleep timer in \(.applicationName)",
                "Start sleep timer on \(\.$device) in \(.applicationName)"
            ],
            shortTitle: "Sleep Timer",
            systemImageName: "moon.zzz.fill"
        )
    }
}
