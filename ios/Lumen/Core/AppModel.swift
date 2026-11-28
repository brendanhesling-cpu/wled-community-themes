import Foundation
import SwiftUI
import AppIntents
import WidgetKit

enum AppTab: String, CaseIterable, Hashable {
    case home, control, effects, presets, settings
}

/// App-wide state: the list of lights, groups, favourites and navigation.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var devices: [SavedDevice] = []
    @Published private(set) var groups: [DeviceGroup] = []
    @Published var selectedID: UUID? {
        didSet {
            guard oldValue != selectedID else { return }
            DeviceStore.selectedDeviceID = selectedID
            if let c = selected { c.activate() }
        }
    }
    @Published var tab: AppTab = .home
    @Published var showAddDevice = false
    @Published var favoriteColors: [RGBW] = DeviceStore.favoriteColors {
        didSet { DeviceStore.favoriteColors = favoriteColors }
    }
    @Published var recentColors: [RGBW] = DeviceStore.recentColors {
        didSet { DeviceStore.recentColors = recentColors }
    }
    @Published var favoriteEffects: Set<String> = DeviceStore.favoriteEffects {
        didSet { DeviceStore.favoriteEffects = favoriteEffects }
    }
    @Published var favoritePalettes: Set<String> = DeviceStore.favoritePalettes {
        didSet { DeviceStore.favoritePalettes = favoritePalettes }
    }

    private var controllers: [UUID: DeviceController] = [:]
    private var isForeground = false

    init() {
        devices = DeviceStore.loadDevices()
        groups = DeviceStore.loadGroups()

        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "LumenDemo"), !devices.contains(where: { $0.isDemo }) {
            addDemoDevice()
        }

        selectedID = DeviceStore.selectedDeviceID.flatMap { id in devices.first { $0.id == id }?.id } ?? devices.first?.id

        if let raw = defaults.string(forKey: "LumenTab"), let t = AppTab(rawValue: raw) {
            tab = t
        } else if !devices.isEmpty {
            tab = .control
        }
    }

    // MARK: Controllers

    func controller(for device: SavedDevice) -> DeviceController {
        if let c = controllers[device.id] { return c }
        let c = DeviceController(device: device)
        controllers[device.id] = c
        if isForeground { c.activate() }
        return c
    }

    var selected: DeviceController? {
        guard let id = selectedID, let d = devices.first(where: { $0.id == id }) else { return nil }
        return controller(for: d)
    }

    func select(_ device: SavedDevice, openControl: Bool = true) {
        selectedID = device.id
        if openControl { tab = .control }
    }

    // MARK: Lifecycle

    func enterForeground() {
        isForeground = true
        for d in devices { controller(for: d).activate() }
    }

    func enterBackground() {
        isForeground = false
        for c in controllers.values { c.deactivate() }
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Devices

    @discardableResult
    func addDevice(name: String, host: String, mac: String? = nil) -> SavedDevice {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = devices.first(where: {
            (mac != nil && $0.mac == mac) || $0.host.caseInsensitiveCompare(cleanHost) == .orderedSame
        }) {
            var updated = existing
            updated.host = cleanHost
            if let mac { updated.mac = mac }
            replace(updated)
            selectedID = updated.id
            return updated
        }
        let d = SavedDevice(name: name.isEmpty ? "Light" : name, host: cleanHost, mac: mac)
        devices.append(d)
        persist()
        selectedID = d.id
        Haptics.success()
        return d
    }

    func addDemoDevice() {
        if let existing = devices.first(where: { $0.isDemo }) {
            selectedID = existing.id
            return
        }
        let d = SavedDevice(name: "Demo Light", host: "demo.local", isDemo: true, iconName: "sparkles")
        devices.append(d)
        persist()
        selectedID = d.id
    }

    func replace(_ device: SavedDevice) {
        guard let i = devices.firstIndex(where: { $0.id == device.id }) else { return }
        devices[i] = device
        controllers[device.id]?.update(device: device)
        persist()
    }

    func rename(_ id: UUID, to name: String) {
        guard var d = devices.first(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        d.name = trimmed
        replace(d)
    }

    func setIcon(_ id: UUID, icon: String) {
        guard var d = devices.first(where: { $0.id == id }) else { return }
        d.iconName = icon
        replace(d)
    }

    func remove(_ id: UUID) {
        controllers[id]?.deactivate()
        controllers[id] = nil
        devices.removeAll { $0.id == id }
        for i in groups.indices { groups[i].deviceIDs.removeAll { $0 == id } }
        persist()
        persistGroups()
        if selectedID == id { selectedID = devices.first?.id }
    }

    func moveDevices(from source: IndexSet, to destination: Int) {
        devices.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    private func persist() {
        DeviceStore.saveDevices(devices)
        LumenShortcuts.updateAppShortcutParameters()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Groups

    func saveGroup(_ group: DeviceGroup) {
        if let i = groups.firstIndex(where: { $0.id == group.id }) {
            groups[i] = group
        } else {
            groups.append(group)
        }
        persistGroups()
    }

    func deleteGroup(_ id: UUID) {
        groups.removeAll { $0.id == id }
        persistGroups()
    }

    private func persistGroups() {
        DeviceStore.saveGroups(groups)
    }

    func devices(in group: DeviceGroup) -> [SavedDevice] {
        group.deviceIDs.compactMap { id in devices.first { $0.id == id } }
    }

    func setPower(_ on: Bool, group: DeviceGroup) {
        Haptics.rigid()
        for d in devices(in: group) { controller(for: d).send(["on": on]) }
    }

    func setBrightness(_ bri: Int, group: DeviceGroup, final: Bool) {
        for d in devices(in: group) { controller(for: d).setBrightness(bri, final: final) }
    }

    func loadPreset(_ id: Int, group: DeviceGroup) {
        for d in devices(in: group) { controller(for: d).loadPreset(id) }
    }

    func setColor(_ color: RGBW, group: DeviceGroup) {
        for d in devices(in: group) { controller(for: d).setColor(color, slot: 0, final: true) }
    }

    func setPowerAll(_ on: Bool) {
        Haptics.rigid()
        for d in devices { controller(for: d).send(["on": on]) }
    }

    // MARK: Favourites

    func rememberColor(_ c: RGBW) {
        var list = recentColors.filter { $0 != c }
        list.insert(c, at: 0)
        recentColors = Array(list.prefix(12))
    }

    func toggleFavorite(color: RGBW) {
        if let i = favoriteColors.firstIndex(of: color) {
            favoriteColors.remove(at: i)
        } else {
            favoriteColors.insert(color, at: 0)
            Haptics.success()
        }
    }

    func toggleFavorite(effect name: String) {
        if favoriteEffects.contains(name) { favoriteEffects.remove(name) } else { favoriteEffects.insert(name); Haptics.success() }
    }

    func toggleFavorite(palette name: String) {
        if favoritePalettes.contains(name) { favoritePalettes.remove(name) } else { favoritePalettes.insert(name); Haptics.success() }
    }
}
