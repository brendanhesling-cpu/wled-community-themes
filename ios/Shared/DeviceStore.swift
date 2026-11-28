import Foundation

enum AppGroup {
    /// Read from Info.plist (`LumenAppGroup`) so the ID only lives in one place.
    static let identifier: String = {
        if let id = Bundle.main.object(forInfoDictionaryKey: "LumenAppGroup") as? String,
           !id.isEmpty, !id.contains("$(") {
            return id
        }
        return "group.lumen.shared"
    }()

    /// Shared between the app and its widgets. Falls back to the app's own
    /// storage if the App Group isn't set up, so nothing ever breaks.
    static let defaults: UserDefaults = UserDefaults(suiteName: identifier) ?? .standard
}

/// A light the user has added to the app.
struct SavedDevice: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var host: String
    var mac: String?
    var isDemo: Bool
    var addedAt: Date
    var iconName: String
    var lastKnownOn: Bool?
    var lastKnownBrightness: Int?
    var lastKnownColor: RGBW?

    init(id: UUID = UUID(), name: String, host: String, mac: String? = nil, isDemo: Bool = false,
         iconName: String = "lightbulb.led.fill") {
        self.id = id
        self.name = name
        self.host = host
        self.mac = mac
        self.isDemo = isDemo
        self.addedAt = Date()
        self.iconName = iconName
    }

    enum CodingKeys: String, CodingKey {
        case id, name, host, mac, isDemo, addedAt, iconName, lastKnownOn, lastKnownBrightness, lastKnownColor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "Light"
        host = (try? c.decode(String.self, forKey: .host)) ?? ""
        mac = try? c.decodeIfPresent(String.self, forKey: .mac)
        isDemo = (try? c.decode(Bool.self, forKey: .isDemo)) ?? false
        addedAt = (try? c.decode(Date.self, forKey: .addedAt)) ?? Date()
        iconName = (try? c.decode(String.self, forKey: .iconName)) ?? "lightbulb.led.fill"
        lastKnownOn = try? c.decodeIfPresent(Bool.self, forKey: .lastKnownOn)
        lastKnownBrightness = try? c.decodeIfPresent(Int.self, forKey: .lastKnownBrightness)
        lastKnownColor = try? c.decodeIfPresent(RGBW.self, forKey: .lastKnownColor)
    }

    static let iconChoices = [
        "lightbulb.led.fill", "lightbulb.fill", "lamp.desk.fill", "lamp.floor.fill", "lamp.table.fill",
        "light.strip.2.fill", "light.panel.fill", "chandelier.fill", "light.cylindrical.ceiling.fill",
        "sofa.fill", "bed.double.fill", "tv.fill", "desktopcomputer", "gamecontroller.fill",
        "tree.fill", "house.fill", "sparkles", "star.fill", "moon.stars.fill", "car.fill"
    ]
}

struct DeviceGroup: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var deviceIDs: [UUID]
    var iconName: String = "square.grid.2x2.fill"
}

/// Persists devices, groups and favourites in the shared App Group.
enum DeviceStore {
    private static let devicesKey = "lumen.devices.v1"
    private static let groupsKey = "lumen.groups.v1"
    private static let selectedKey = "lumen.selectedDevice"
    private static let favoriteColorsKey = "lumen.favoriteColors"
    private static let recentColorsKey = "lumen.recentColors"
    private static let favoriteEffectsKey = "lumen.favoriteEffects"
    private static let favoritePalettesKey = "lumen.favoritePalettes"

    private static var defaults: UserDefaults { AppGroup.defaults }

    static func loadDevices() -> [SavedDevice] {
        guard let data = defaults.data(forKey: devicesKey),
              let list = try? JSONDecoder().decode([SavedDevice].self, from: data) else { return [] }
        return list
    }

    static func saveDevices(_ devices: [SavedDevice]) {
        if let data = try? JSONEncoder().encode(devices) {
            defaults.set(data, forKey: devicesKey)
        }
    }

    static func device(id: UUID) -> SavedDevice? {
        loadDevices().first { $0.id == id }
    }

    static func updateSnapshot(id: UUID, on: Bool?, brightness: Int?, color: RGBW?) {
        var list = loadDevices()
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        if let on { list[i].lastKnownOn = on }
        if let brightness { list[i].lastKnownBrightness = brightness }
        if let color { list[i].lastKnownColor = color }
        saveDevices(list)
    }

    static func loadGroups() -> [DeviceGroup] {
        guard let data = defaults.data(forKey: groupsKey),
              let list = try? JSONDecoder().decode([DeviceGroup].self, from: data) else { return [] }
        return list
    }

    static func saveGroups(_ groups: [DeviceGroup]) {
        if let data = try? JSONEncoder().encode(groups) {
            defaults.set(data, forKey: groupsKey)
        }
    }

    static var selectedDeviceID: UUID? {
        get { defaults.string(forKey: selectedKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: selectedKey) }
    }

    static var favoriteColors: [RGBW] {
        get { decode([RGBW].self, favoriteColorsKey) ?? [] }
        set { encode(newValue, favoriteColorsKey) }
    }

    static var recentColors: [RGBW] {
        get { decode([RGBW].self, recentColorsKey) ?? [] }
        set { encode(Array(newValue.prefix(12)), recentColorsKey) }
    }

    /// Stored by name so favourites carry across devices.
    static var favoriteEffects: Set<String> {
        get { Set(decode([String].self, favoriteEffectsKey) ?? []) }
        set { encode(Array(newValue).sorted(), favoriteEffectsKey) }
    }

    static var favoritePalettes: Set<String> {
        get { Set(decode([String].self, favoritePalettesKey) ?? []) }
        set { encode(Array(newValue).sorted(), favoritePalettesKey) }
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func encode<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
