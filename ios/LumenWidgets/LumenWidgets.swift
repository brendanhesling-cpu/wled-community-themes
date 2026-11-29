import AppIntents
import SwiftUI
import WidgetKit

@main
struct LumenWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LightWidget()
        PowerControl()
        SleepTimerLiveActivity()
    }
}

// MARK: - Timeline

struct QuickPreset: Hashable {
    var id: Int
    var name: String
    var label: String
}

struct LightEntry: TimelineEntry {
    var date: Date
    var device: DeviceEntity?
    var deviceID: UUID?
    var name: String
    var icon: String
    var isOn: Bool
    var brightness: Int
    var color: RGBW
    var reachable: Bool
    var presets: [QuickPreset]
    var hasDevices: Bool

    var percent: Int { Int((Double(brightness) / 255 * 100).rounded()) }

    static let placeholder = LightEntry(date: Date(), device: nil, deviceID: nil, name: "Desk Light",
                                        icon: "lightbulb.led.fill", isOn: true, brightness: 180,
                                        color: RGBW(r: 255, g: 70, b: 150), reachable: true,
                                        presets: [QuickPreset(id: 1, name: "Cozy", label: "🕯️"),
                                                  QuickPreset(id: 2, name: "Ocean", label: "🌊"),
                                                  QuickPreset(id: 3, name: "Party", label: "🎉")],
                                        hasDevices: true)
}

struct LightProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LightEntry {
        .placeholder
    }

    func snapshot(for configuration: LightWidgetConfiguration, in context: Context) async -> LightEntry {
        if context.isPreview && DeviceStore.loadDevices().isEmpty { return .placeholder }
        return await load(configuration, family: context.family)
    }

    func timeline(for configuration: LightWidgetConfiguration, in context: Context) async -> Timeline<LightEntry> {
        let entry = await load(configuration, family: context.family)
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func load(_ configuration: LightWidgetConfiguration, family: WidgetFamily) async -> LightEntry {
        let devices = DeviceStore.loadDevices()
        let chosen: SavedDevice? = {
            if let e = configuration.device, let d = devices.first(where: { $0.id.uuidString == e.id }) { return d }
            if let sel = DeviceStore.selectedDeviceID, let d = devices.first(where: { $0.id == sel }) { return d }
            return devices.first
        }()
        guard let d = chosen else {
            return LightEntry(date: Date(), device: nil, deviceID: nil, name: "No light", icon: "lightbulb.slash",
                              isOn: false, brightness: 0, color: .black, reachable: false, presets: [], hasDevices: false)
        }
        var entry = LightEntry(date: Date(), device: DeviceEntity(d), deviceID: d.id, name: d.name, icon: d.iconName,
                               isOn: d.lastKnownOn ?? false, brightness: d.lastKnownBrightness ?? 0,
                               color: d.lastKnownColor ?? RGBW(r: 255, g: 160, b: 60), reachable: false,
                               presets: [], hasDevices: true)
        guard let client = WLEDClient.make(for: d, timeout: 4) else { return entry }
        if let state = try? await client.fetchState() {
            entry.isOn = state.isOn
            entry.brightness = state.brightness
            if let c = state.mainSegment?.color(0), !c.isBlack { entry.color = c }
            entry.reachable = true
            DeviceStore.updateSnapshot(id: d.id, on: state.on, brightness: state.bri, color: state.mainSegment?.color(0))
        }
        if family == .systemMedium || family == .systemLarge, let list = try? await client.fetchPresets() {
            entry.presets = list.filter { !$0.isPlaylist }.prefix(family == .systemLarge ? 6 : 3).map {
                QuickPreset(id: $0.id, name: $0.name, label: $0.quickLabel ?? String($0.name.prefix(1)).uppercased())
            }
        }
        return entry
    }
}

// MARK: - Widget

struct LightWidget: Widget {
    let kind = "LumenLightWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: LightWidgetConfiguration.self, provider: LightProvider()) { entry in
            LightWidgetView(entry: entry)
        }
        .configurationDisplayName("Light")
        .description("See and switch a WLED light, nudge brightness and load presets.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LightWidgetView: View {
    var entry: LightEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) { background }
            .widgetURL(entry.deviceID.flatMap { URL(string: "lumen://device/\($0.uuidString)") })
    }

    @ViewBuilder
    private var content: some View {
        if !entry.hasDevices {
            VStack(spacing: 6) {
                Image(systemName: "lightbulb.led")
                    .font(.title2)
                Text("Open Lumen to add a light")
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
        } else {
            switch family {
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            case .accessoryInline: inline
            case .systemMedium: medium
            case .systemLarge: large
            default: small
            }
        }
    }

    @ViewBuilder
    private var background: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline:
            Color.clear
        default:
            if entry.isOn {
                LinearGradient(colors: [entry.color.color.opacity(0.95), entry.color.color.opacity(0.55), .black.opacity(0.85)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                LinearGradient(colors: [Color(white: 0.16), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    private var statusText: String {
        if !entry.reachable && entry.device != nil { return entry.isOn ? "\(entry.percent)% · offline" : "Offline" }
        return entry.isOn ? "\(entry.percent)%" : "Off"
    }

    private var powerButton: some View {
        Button(intent: TogglePowerIntent(device: entry.device)) {
            Image(systemName: "power")
                .font(.system(size: 17, weight: .bold))
                .frame(width: 38, height: 38)
                .background(entry.isOn ? Color.white : Color.white.opacity(0.18), in: Circle())
                .foregroundStyle(entry.isOn ? entry.color.color.mixed(darken: 0.3) : Color.white)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.isOn ? "Turn off" : "Turn on")
    }

    private var header: some View {
        HStack(alignment: .top) {
            Image(systemName: entry.icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.2), in: Circle())
            Spacer()
            powerButton
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            Spacer(minLength: 4)
            Text(entry.name)
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(statusText)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    private var brightnessButtons: some View {
        HStack(spacing: 8) {
            Button(intent: StepBrightnessIntent(device: entry.device, step: -15)) {
                Image(systemName: "sun.min.fill")
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(.white.opacity(0.18), in: Capsule())
            }
            .accessibilityLabel("Dimmer")
            Button(intent: StepBrightnessIntent(device: entry.device, step: 15)) {
                Image(systemName: "sun.max.fill")
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(.white.opacity(0.18), in: Capsule())
            }
            .accessibilityLabel("Brighter")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .font(.subheadline.weight(.bold))
    }

    private func presetButton(_ p: QuickPreset) -> some View {
        Button(intent: LoadPresetIntent(device: entry.device, presetID: p.id)) {
            HStack(spacing: 6) {
                Text(p.label).font(.subheadline)
                Text(p.name).font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(.white.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private var medium: some View {
        HStack(spacing: 14) {
            small
            VStack(spacing: 6) {
                brightnessButtons
                if entry.presets.isEmpty {
                    Spacer()
                } else {
                    ForEach(entry.presets.prefix(2), id: \.self) { presetButton($0) }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.title3.weight(.bold)).foregroundStyle(.white)
                Text(statusText).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
            }
            brightnessButtons
            if !entry.presets.isEmpty {
                Text("Presets").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.7))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(entry.presets, id: \.self) { presetButton($0) }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var circular: some View {
        Button(intent: TogglePowerIntent(device: entry.device)) {
            Gauge(value: Double(entry.isOn ? entry.brightness : 0), in: 0...255) {
                Image(systemName: "lightbulb")
            } currentValueLabel: {
                Image(systemName: entry.isOn ? "lightbulb.fill" : "lightbulb")
            }
            .gaugeStyle(.accessoryCircular)
        }
        .buttonStyle(.plain)
        .widgetAccentable()
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(entry.name, systemImage: entry.isOn ? "lightbulb.fill" : "lightbulb")
                .font(.headline)
                .widgetAccentable()
            Text(statusText).font(.caption)
            Gauge(value: Double(entry.isOn ? entry.brightness : 0), in: 0...255) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
        }
    }

    private var inline: some View {
        Label("\(entry.name) \(statusText)", systemImage: entry.isOn ? "lightbulb.fill" : "lightbulb")
    }
}

private extension Color {
    func mixed(darken amount: Double) -> Color {
        self.opacity(1 - amount * 0.2)
    }
}

// MARK: - Control Center

struct PowerValue {
    var isOn: Bool
    var name: String
    var device: DeviceEntity?
}

struct PowerValueProvider: AppIntentControlValueProvider {
    func previewValue(configuration: LightControlConfiguration) -> PowerValue {
        PowerValue(isOn: true, name: configuration.device?.name ?? "Light", device: configuration.device)
    }

    func currentValue(configuration: LightControlConfiguration) async throws -> PowerValue {
        guard let d = try? IntentSupport.resolve(configuration.device) else {
            return PowerValue(isOn: false, name: "Light", device: nil)
        }
        var on = d.lastKnownOn ?? false
        if let client = WLEDClient.make(for: d, timeout: 3), let state = try? await client.fetchState() {
            on = state.isOn
        }
        return PowerValue(isOn: on, name: configuration.device?.name ?? d.name, device: configuration.device ?? DeviceEntity(d))
    }
}

struct PowerControl: ControlWidget {
    static let kind = "LumenPowerControl"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: Self.kind, provider: PowerValueProvider()) { value in
            ControlWidgetToggle(value.name, isOn: value.isOn, action: SetPowerIntent(device: value.device, on: !value.isOn)) { isOn in
                Label(isOn ? "On" : "Off", systemImage: isOn ? "lightbulb.max.fill" : "lightbulb")
            }
            .tint(.orange)
        }
        .displayName("Light power")
        .description("Turn a WLED light on or off.")
    }
}
