import AppIntents
import Foundation
import WidgetKit

// MARK: - Device entity (lets Siri, Shortcuts and widgets pick a light)

struct DeviceEntity: AppEntity, Identifiable, Hashable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Light"
    static let defaultQuery = DeviceQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(_ device: SavedDevice) {
        self.id = device.id.uuidString
        self.name = device.name
    }
}

struct DeviceQuery: EntityQuery {
    init() {}

    func entities(for identifiers: [String]) async throws -> [DeviceEntity] {
        let all = DeviceStore.loadDevices()
        return identifiers.compactMap { id in all.first { $0.id.uuidString == id }.map(DeviceEntity.init) }
    }

    func suggestedEntities() async throws -> [DeviceEntity] {
        DeviceStore.loadDevices().map(DeviceEntity.init)
    }

    func defaultResult() async -> DeviceEntity? {
        let all = DeviceStore.loadDevices()
        if let sel = DeviceStore.selectedDeviceID, let d = all.first(where: { $0.id == sel }) {
            return DeviceEntity(d)
        }
        return all.first.map(DeviceEntity.init)
    }
}

enum LumenIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noDevices
    case unreachable

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noDevices: return "Add a light in Lumen first."
        case .unreachable: return "Couldn't reach that light."
        }
    }
}

enum IntentSupport {
    static func resolve(_ entity: DeviceEntity?) throws -> SavedDevice {
        let all = DeviceStore.loadDevices()
        if let entity, let d = all.first(where: { $0.id.uuidString == entity.id }) { return d }
        if let sel = DeviceStore.selectedDeviceID, let d = all.first(where: { $0.id == sel }) { return d }
        if let first = all.first { return first }
        throw LumenIntentError.noDevices
    }

    static func client(for device: SavedDevice) throws -> WLEDClient {
        guard let c = WLEDClient.make(for: device, timeout: 5) else { throw LumenIntentError.unreachable }
        return c
    }

    static func finish(_ device: SavedDevice, state: WLEDState?) {
        if let state {
            DeviceStore.updateSnapshot(id: device.id, on: state.on, brightness: state.bri,
                                       color: state.mainSegment?.color(0))
        }
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }
}

// MARK: - Power

struct TogglePowerIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Light"

    @Parameter(title: "Light")
    var device: DeviceEntity?

    init() {}

    init(device: DeviceEntity?) {
        self.device = device
    }

    func perform() async throws -> some IntentResult {
        let d = try IntentSupport.resolve(device)
        let client = try IntentSupport.client(for: d)
        do {
            let state = try await client.togglePower()
            IntentSupport.finish(d, state: state)
        } catch {
            throw LumenIntentError.unreachable
        }
        return .result()
    }
}

/// Used by the Control Center toggle and the "Turn light on/off" shortcut.
struct SetPowerIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Turn Light On or Off"

    @Parameter(title: "Light")
    var device: DeviceEntity?

    @Parameter(title: "On")
    var value: Bool

    init() {}

    init(device: DeviceEntity?, on: Bool) {
        self.device = device
        self.value = on
    }

    func perform() async throws -> some IntentResult {
        let d = try IntentSupport.resolve(device)
        let client = try IntentSupport.client(for: d)
        do {
            let state = try await client.send(["on": value], returnState: true)
            IntentSupport.finish(d, state: state)
        } catch {
            throw LumenIntentError.unreachable
        }
        return .result()
    }
}

// MARK: - Brightness

struct SetBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Light Brightness"

    @Parameter(title: "Light")
    var device: DeviceEntity?

    @Parameter(title: "Brightness (%)", default: 50)
    var percent: Int

    init() {}

    init(device: DeviceEntity?, percent: Int) {
        self.device = device
        self.percent = percent
    }

    func perform() async throws -> some IntentResult {
        let d = try IntentSupport.resolve(device)
        let client = try IntentSupport.client(for: d)
        let bri = max(1, min(255, Int((Double(max(0, min(100, percent))) / 100.0 * 255).rounded())))
        do {
            let state = try await client.send(["on": percent > 0, "bri": bri], returnState: true)
            IntentSupport.finish(d, state: state)
        } catch {
            throw LumenIntentError.unreachable
        }
        return .result()
    }
}

/// Nudges brightness up or down (used by widget buttons).
struct StepBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Adjust Light Brightness"

    @Parameter(title: "Light")
    var device: DeviceEntity?

    @Parameter(title: "Step (%)", default: 10)
    var step: Int

    init() {}

    init(device: DeviceEntity?, step: Int) {
        self.device = device
        self.step = step
    }

    func perform() async throws -> some IntentResult {
        let d = try IntentSupport.resolve(device)
        let client = try IntentSupport.client(for: d)
        do {
            let current = try await client.fetchState()
            let delta = Int(Double(step) / 100.0 * 255)
            let bri = max(1, min(255, current.brightness + delta))
            let state = try await client.send(["on": true, "bri": bri], returnState: true)
            IntentSupport.finish(d, state: state)
        } catch {
            throw LumenIntentError.unreachable
        }
        return .result()
    }
}

// MARK: - Presets

struct LoadPresetIntent: AppIntent {
    static let title: LocalizedStringResource = "Load Light Preset"

    @Parameter(title: "Light")
    var device: DeviceEntity?

    @Parameter(title: "Preset number", default: 1)
    var presetID: Int

    init() {}

    init(device: DeviceEntity?, presetID: Int) {
        self.device = device
        self.presetID = presetID
    }

    func perform() async throws -> some IntentResult {
        let d = try IntentSupport.resolve(device)
        let client = try IntentSupport.client(for: d)
        do {
            let state = try await client.send(["ps": presetID], returnState: true)
            IntentSupport.finish(d, state: state)
        } catch {
            throw LumenIntentError.unreachable
        }
        return .result()
    }
}

// MARK: - Color

enum NamedLightColor: String, AppEnum {
    case red, orange, yellow, green, cyan, blue, purple, pink, white, warmWhite

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Color"
    static let caseDisplayRepresentations: [NamedLightColor: DisplayRepresentation] = [
        .red: "Red", .orange: "Orange", .yellow: "Yellow", .green: "Green", .cyan: "Cyan",
        .blue: "Blue", .purple: "Purple", .pink: "Pink", .white: "White", .warmWhite: "Warm white"
    ]

    var rgb: RGBW {
        switch self {
        case .red: return RGBW(r: 255, g: 0, b: 0)
        case .orange: return RGBW(r: 255, g: 100, b: 0)
        case .yellow: return RGBW(r: 255, g: 200, b: 0)
        case .green: return RGBW(r: 0, g: 255, b: 0)
        case .cyan: return RGBW(r: 0, g: 255, b: 255)
        case .blue: return RGBW(r: 0, g: 40, b: 255)
        case .purple: return RGBW(r: 140, g: 0, b: 255)
        case .pink: return RGBW(r: 255, g: 0, b: 140)
        case .white: return RGBW(r: 255, g: 255, b: 255)
        case .warmWhite: return RGBW.kelvin(2700)
        }
    }
}

struct SetColorIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Light Color"

    @Parameter(title: "Light")
    var device: DeviceEntity?

    @Parameter(title: "Color", default: .warmWhite)
    var color: NamedLightColor

    init() {}

    func perform() async throws -> some IntentResult {
        let d = try IntentSupport.resolve(device)
        let client = try IntentSupport.client(for: d)
        do {
            let current = try await client.fetchState()
            let ids = current.selectedSegments.map { $0.id }
            let rgb = color.rgb.array(includeWhite: false)
            let segs: [[String: Any]] = (ids.isEmpty ? [0] : ids).map { id -> [String: Any] in
                ["id": id, "fx": 0, "col": [rgb]]
            }
            let state = try await client.send(["on": true, "seg": segs], returnState: true)
            IntentSupport.finish(d, state: state)
        } catch {
            throw LumenIntentError.unreachable
        }
        return .result()
    }
}

// MARK: - Nightlight

struct StartNightlightIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Light Sleep Timer"

    @Parameter(title: "Light")
    var device: DeviceEntity?

    @Parameter(title: "Minutes", default: 30)
    var minutes: Int

    init() {}

    func perform() async throws -> some IntentResult {
        let d = try IntentSupport.resolve(device)
        let client = try IntentSupport.client(for: d)
        do {
            let nl: [String: Any] = ["on": true, "dur": max(1, min(255, minutes)), "mode": 1, "tbri": 0]
            let state = try await client.send(["on": true, "nl": nl], returnState: true)
            IntentSupport.finish(d, state: state)
        } catch {
            throw LumenIntentError.unreachable
        }
        return .result()
    }
}

// MARK: - Widget / control configuration

struct LightWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Light"

    @Parameter(title: "Light")
    var device: DeviceEntity?

    init() {}
}

struct LightControlConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Light"

    @Parameter(title: "Light")
    var device: DeviceEntity?

    init() {}

    func perform() async throws -> some IntentResult {
        .result()
    }
}
