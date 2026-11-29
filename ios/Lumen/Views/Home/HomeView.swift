import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editingGroup: DeviceGroup?
    @State private var renaming: SavedDevice?
    @State private var newName = ""
    @State private var confirmAllOff = false
    @AppStorage(SettingKey.confirmPowerAll) private var confirmPowerAll = false

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if model.devices.isEmpty {
                        WelcomeCard()
                    } else {
                        header
                        ScenesRow()
                        if !model.groups.isEmpty || model.devices.count > 1 { groupsSection }
                        lightsSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background {
                if let c = model.selected { AmbientBackground(controller: c) }
                else { Color(uiColor: .systemGroupedBackground).ignoresSafeArea() }
            }
            .navigationTitle("Lumen")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.showAddDevice = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add a light")
                }
            }
            .refreshable {
                for d in model.devices { await model.controller(for: d).refresh(full: false) }
            }
            .sheet(item: $editingGroup) { g in
                GroupEditorView(group: g)
                    .environmentObject(model)
            }
            .alert("Rename light", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Save") {
                    if let r = renaming { model.rename(r.id, to: newName) }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
            .confirmationDialog("Turn off every light?", isPresented: $confirmAllOff, titleVisibility: .visible) {
                Button("Turn all off", role: .destructive) { model.setPowerAll(false) }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(greeting)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button {
                    model.setPowerAll(true)
                } label: {
                    Label("All on", systemImage: "lightbulb.max.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    if confirmPowerAll { confirmAllOff = true } else { model.setPowerAll(false) }
                } label: {
                    Label("All off", systemImage: "lightbulb.slash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Good night"
        }
    }

    private var groupsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Groups").font(.title3.weight(.bold))
                Spacer()
                Button {
                    editingGroup = DeviceGroup(name: "", deviceIDs: [])
                } label: {
                    Label("New group", systemImage: "plus.circle.fill")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                }
                .accessibilityLabel("New group")
            }
            if model.groups.isEmpty {
                Text("Make a group to control several lights at once.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(model.groups) { g in
                            GroupCard(group: g) { editingGroup = g }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var lightsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lights").font(.title3.weight(.bold))
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(model.devices) { d in
                    DeviceCard(controller: model.controller(for: d), isSelected: d.id == model.selectedID) {
                        model.select(d)
                    }
                    .contextMenu {
                        Button {
                            model.select(d)
                        } label: { Label("Open", systemImage: "slider.horizontal.3") }
                        Button {
                            newName = d.name
                            renaming = d
                        } label: { Label("Rename", systemImage: "pencil") }
                        Menu {
                            ForEach(SavedDevice.iconChoices, id: \.self) { icon in
                                Button {
                                    model.setIcon(d.id, icon: icon)
                                } label: { Label(icon, systemImage: icon) }
                            }
                        } label: { Label("Change icon", systemImage: "app.badge") }
                        Divider()
                        Button(role: .destructive) {
                            model.remove(d.id)
                        } label: { Label("Remove from app", systemImage: "trash") }
                    }
                }
                AddLightCard { model.showAddDevice = true }
            }
        }
    }
}

struct DeviceCard: View {
    @ObservedObject var controller: DeviceController
    var isSelected: Bool
    var onOpen: () -> Void

    var body: some View {
        let on = controller.isOn
        let color = controller.primaryColor
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                ZStack {
                    Circle()
                        .fill(on ? AnyShapeStyle(color.color.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)))
                        .frame(width: 44, height: 44)
                        .shadow(color: on ? color.color.opacity(0.6) : .clear, radius: 10)
                    Image(systemName: controller.device.iconName)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(on ? (color.isDark ? Color.white : Color.black.opacity(0.75)) : Color.secondary)
                }
                Spacer()
                Toggle("Power", isOn: Binding(get: { on }, set: { controller.setPower($0) }))
                    .labelsHidden()
                    .disabled(!controller.connection.isOnline && controller.state == nil)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(controller.device.name)
                    .font(.headline)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    StatusDot(connection: controller.connection)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if on {
                MiniBrightness(controller: controller)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.06)),
                              lineWidth: isSelected ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture(perform: onOpen)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: on)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var subtitle: String {
        switch controller.connection {
        case .offline: return "Offline"
        case .connecting where controller.state == nil: return "Connecting…"
        default:
            if !controller.isOn { return "Off" }
            return "\(AppSettings.formatBrightness(controller.brightness)) · \(controller.currentEffect?.name ?? "Solid")"
        }
    }
}

private struct MiniBrightness: View {
    @ObservedObject var controller: DeviceController

    var body: some View {
        PillSlider(title: "", systemImage: "sun.max.fill", value: Double(controller.brightness), range: 1...255,
                   height: 30, format: { _ in "" }) { v, final in
            controller.setBrightness(Int(v), final: final)
        }
        .labelsHidden()
    }
}

private struct AddLightCard: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.title2.weight(.semibold))
                Text("Add light")
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 128)
            .foregroundStyle(.tint)
            .background {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .opacity(0.6)
            }
        }
        .buttonStyle(PressableStyle())
    }
}

struct GroupCard: View {
    @EnvironmentObject private var model: AppModel
    var group: DeviceGroup
    var onEdit: () -> Void

    var body: some View {
        let members = model.devices(in: group)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: group.iconName)
                    .font(.headline)
                    .foregroundStyle(.tint)
                Text(group.name.isEmpty ? "Group" : group.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Menu {
                    Button { onEdit() } label: { Label("Edit group", systemImage: "pencil") }
                    Button(role: .destructive) { model.deleteGroup(group.id) } label: { Label("Delete group", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                }
            }
            Text("\(members.count) light\(members.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button {
                    model.setPower(true, group: group)
                } label: {
                    Image(systemName: "power").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    model.setPower(false, group: group)
                } label: {
                    Image(systemName: "moon.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 190)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct WelcomeCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(AngularGradient(colors: [.pink, .orange, .yellow, .green, .cyan, .blue, .purple, .pink], center: .center))
                    .frame(width: 120, height: 120)
                    .blur(radius: 24)
                    .opacity(0.8)
                Image(systemName: "lightbulb.led.wide.fill")
                    .font(.system(size: 54, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(radius: 8)
            }
            .padding(.top, 30)
            VStack(spacing: 8) {
                Text("Welcome to Lumen")
                    .font(.largeTitle.weight(.bold))
                Text("Control every WLED light on your Wi-Fi: colors, effects, segments, presets, playlists and more.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: 12) {
                Button {
                    model.showAddDevice = true
                } label: {
                    Label("Find my lights", systemImage: "dot.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    model.addDemoDevice()
                    model.tab = .control
                } label: {
                    Label("Try the demo light", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
    }
}
