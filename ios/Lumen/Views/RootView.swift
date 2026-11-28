import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingKey.appearance) private var appearance = 0
    @AppStorage(SettingKey.accent) private var accentRaw = AccentChoice.followLight.rawValue
    @AppStorage(SettingKey.keepAwake) private var keepAwake = false

    var body: some View {
        Group {
            if let c = model.selected {
                tabs.modifier(LightTint(controller: c))
            } else {
                tabs.tint((AccentChoice(rawValue: accentRaw) ?? .followLight).color(light: nil))
            }
        }
        .preferredColorScheme(appearance == 1 ? .light : (appearance == 2 ? .dark : nil))
        .sheet(isPresented: $model.showAddDevice) {
            AddDeviceView()
                .environmentObject(model)
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = keepAwake }
        .onChange(of: keepAwake) { _, v in UIApplication.shared.isIdleTimerDisabled = v }
    }

    private var tabs: some View {
        TabView(selection: $model.tab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView()
            }
            Tab("Control", systemImage: "slider.horizontal.3", value: AppTab.control) {
                DeviceTab { ControlView(controller: $0) }
            }
            Tab("Effects", systemImage: "sparkles", value: AppTab.effects) {
                DeviceTab { EffectsView(controller: $0) }
            }
            Tab("Presets", systemImage: "square.stack.3d.up.fill", value: AppTab.presets) {
                DeviceTab { PresetsView(controller: $0) }
            }
            Tab("Settings", systemImage: "gearshape.fill", value: AppTab.settings) {
                SettingsView()
            }
        }
    }
}

/// Tints the whole app with the light's current color ("Follow light").
private struct LightTint: ViewModifier {
    @ObservedObject var controller: DeviceController
    @AppStorage(SettingKey.accent) private var accentRaw = AccentChoice.followLight.rawValue

    func body(content: Content) -> some View {
        let choice = AccentChoice(rawValue: accentRaw) ?? .followLight
        let light: RGBW? = controller.isOn ? controller.primaryColor : nil
        return content.tint(choice.color(light: light))
    }
}

/// Shows the selected light's screen, or a friendly prompt if there is none.
struct DeviceTab<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    var content: (DeviceController) -> Content

    init(@ViewBuilder content: @escaping (DeviceController) -> Content) {
        self.content = content
    }

    var body: some View {
        NavigationStack {
            if let c = model.selected {
                content(c)
                    .id(c.id)
            } else {
                EmptyStateView(title: "No lights yet",
                               message: "Add a WLED light, or try the demo light to look around.",
                               systemImage: "lightbulb.led",
                               actionTitle: "Add a light") {
                    model.showAddDevice = true
                }
                .navigationTitle("Lumen")
            }
        }
    }
}

/// A soft wash of the light's color behind every screen.
struct AmbientBackground: View {
    @ObservedObject var controller: DeviceController
    @AppStorage(SettingKey.ambientGlow) private var glow = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            if glow && controller.isOn {
                let colors = controller.mainSegment?.colors.filter { !$0.isBlack } ?? []
                let a = (colors.first ?? controller.primaryColor).color
                let b = (colors.count > 1 ? colors[1] : colors.first ?? controller.primaryColor).color
                RadialGradient(colors: [a.opacity(scheme == .dark ? 0.45 : 0.30), .clear],
                               center: .topLeading, startRadius: 10, endRadius: 520)
                RadialGradient(colors: [b.opacity(scheme == .dark ? 0.30 : 0.18), .clear],
                               center: .topTrailing, startRadius: 10, endRadius: 420)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: controller.primaryColor)
        .animation(.easeInOut(duration: 0.5), value: controller.isOn)
    }
}

/// Toolbar menu for switching between lights.
struct DeviceSwitcher: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController

    var body: some View {
        Menu {
            ForEach(model.devices) { d in
                Button {
                    model.selectedID = d.id
                    Haptics.selection()
                } label: {
                    if d.id == model.selectedID {
                        Label(d.name, systemImage: "checkmark")
                    } else {
                        Label(d.name, systemImage: d.iconName)
                    }
                }
            }
            Divider()
            Button {
                model.showAddDevice = true
            } label: {
                Label("Add a light…", systemImage: "plus")
            }
        } label: {
            HStack(spacing: 6) {
                StatusDot(connection: controller.connection)
                Text(controller.device.name)
                    .font(.headline)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
        }
    }
}

/// Banner shown when a light can't be reached.
struct OfflineBanner: View {
    @ObservedObject var controller: DeviceController

    var body: some View {
        if case .offline(let message) = controller.connection {
            HStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.title3)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Can't reach \(controller.device.name)").font(.subheadline.weight(.semibold))
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Retry") {
                    Task { await controller.refresh(full: true) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(14)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}
