import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingKey.appearance) private var appearance = 0
    @AppStorage(SettingKey.accent) private var accentRaw = AccentChoice.followLight.rawValue
    @AppStorage(SettingKey.haptics) private var haptics = true
    @AppStorage(SettingKey.liveSliders) private var liveSliders = true
    @AppStorage(SettingKey.sliderSendInterval) private var sliderInterval = 80
    @AppStorage(SettingKey.applyEffectDefaults) private var applyDefaults = true
    @AppStorage(SettingKey.showLivePreview) private var showLive = true
    @AppStorage(SettingKey.keepAwake) private var keepAwake = false
    @AppStorage(SettingKey.ambientGlow) private var glow = true
    @AppStorage(SettingKey.brightnessAsPercent) private var percent = true
    @AppStorage(SettingKey.effectLayout) private var layout = 0
    @AppStorage(SettingKey.showEffectFlags) private var showFlags = true
    @AppStorage(SettingKey.confirmPowerAll) private var confirmAll = false
    @AppStorage(SettingKey.shakeToShuffle) private var shake = true
    @State private var editingGroup: DeviceGroup?
    @State private var confirmClearColors = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.devices) { d in
                        NavigationLink {
                            DeviceInfoView(controller: model.controller(for: d))
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: d.iconName)
                                    .foregroundStyle(.tint)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.name)
                                    Text(d.isDemo ? "Demo light" : d.host)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if d.id == model.selectedID {
                                    Text("Selected")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                    .onMove { model.moveDevices(from: $0, to: $1) }
                    .onDelete { idx in
                        let ids = idx.map { model.devices[$0].id }
                        for id in ids { model.remove(id) }
                    }
                    Button {
                        model.showAddDevice = true
                    } label: {
                        Label("Add a light", systemImage: "plus.circle.fill")
                    }
                    if !model.devices.contains(where: { $0.isDemo }) {
                        Button {
                            model.addDemoDevice()
                        } label: {
                            Label("Add the demo light", systemImage: "sparkles")
                        }
                    }
                } header: {
                    HStack {
                        Text("Lights")
                        Spacer()
                        if model.devices.count > 1 { EditButton().font(.caption.weight(.semibold)) }
                    }
                }

                Section("Groups") {
                    ForEach(model.groups) { g in
                        Button {
                            editingGroup = g
                        } label: {
                            HStack {
                                Label(g.name, systemImage: g.iconName)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(g.deviceIDs.count)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { idx in
                        let ids = idx.map { model.groups[$0].id }
                        for id in ids { model.deleteGroup(id) }
                    }
                    Button {
                        editingGroup = DeviceGroup(name: "", deviceIDs: [])
                    } label: {
                        Label("New group", systemImage: "plus.circle.fill")
                    }
                    .disabled(model.devices.isEmpty)
                }

                Section("Appearance") {
                    Picker("Theme", selection: $appearance) {
                        Text("System").tag(0)
                        Text("Light").tag(1)
                        Text("Dark").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Accent color")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 12)], spacing: 12) {
                            ForEach(AccentChoice.allCases) { choice in
                                Button {
                                    accentRaw = choice.rawValue
                                    Haptics.selection()
                                } label: {
                                    ZStack {
                                        if choice == .followLight {
                                            Circle().fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                                        } else {
                                            Circle().fill(choice.color(light: nil))
                                        }
                                        if accentRaw == choice.rawValue {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.heavy))
                                                .foregroundStyle(.white)
                                                .shadow(radius: 2)
                                        }
                                    }
                                    .frame(width: 36, height: 36)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(choice.title)
                                .accessibilityAddTraits(accentRaw == choice.rawValue ? .isSelected : [])
                            }
                        }
                        Text((AccentChoice(rawValue: accentRaw) ?? .followLight) == .followLight
                             ? "The app takes on the color your light is showing."
                             : (AccentChoice(rawValue: accentRaw)?.title ?? ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)

                    Toggle("Ambient glow behind screens", isOn: $glow)
                    Toggle("Live LED preview", isOn: $showLive)
                    Toggle("Show brightness as %", isOn: $percent)
                }

                Section {
                    Toggle("Update while dragging", isOn: $liveSliders)
                    if liveSliders {
                        Stepper(value: $sliderInterval, in: 30...300, step: 10) {
                            HStack {
                                Text("Update rate")
                                Spacer()
                                Text("every \(sliderInterval) ms")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Toggle("Load effect defaults", isOn: $applyDefaults)
                    Toggle("Haptic feedback", isOn: $haptics)
                    Toggle("Shake for a random effect", isOn: $shake)
                    Toggle("Keep screen awake", isOn: $keepAwake)
                    Toggle("Ask before “All off”", isOn: $confirmAll)
                } header: {
                    Text("Controls")
                } footer: {
                    Text("A slower update rate is gentler on older ESP8266 controllers. “Load effect defaults” sets each effect's recommended speed and palette when you pick it.")
                }

                Section("Effects browser") {
                    Picker("Layout", selection: $layout) {
                        Text("Grid").tag(0)
                        Text("List").tag(1)
                    }
                    Toggle("Show effect badges", isOn: $showFlags)
                }

                Section("Saved colors") {
                    HStack {
                        Text("Favorites")
                        Spacer()
                        Text("\(model.favoriteColors.count)").foregroundStyle(.secondary)
                    }
                    Button("Clear recent and favorite colors", role: .destructive) { confirmClearColors = true }
                        .disabled(model.favoriteColors.isEmpty && model.recentColors.isEmpty)
                }

                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(appVersion).foregroundStyle(.secondary)
                    }
                    Link(destination: URL(string: "https://kno.wled.ge")!) {
                        Label("WLED documentation", systemImage: "book")
                    }
                    Link(destination: URL(string: "https://github.com/wled/WLED")!) {
                        Label("WLED project on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                } header: {
                    Text("About")
                } footer: {
                    Text("Lumen is an independent app for lights running the open-source WLED firmware.")
                }
            }
            .navigationTitle("Settings")
            .sheet(item: $editingGroup) { g in
                GroupEditorView(group: g).environmentObject(model)
            }
            .confirmationDialog("Clear all saved colors?", isPresented: $confirmClearColors, titleVisibility: .visible) {
                Button("Clear", role: .destructive) {
                    model.favoriteColors = []
                    model.recentColors = []
                }
            }
        }
    }

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }
}
