import SwiftUI

struct AddDeviceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var discovery = DiscoveryService()

    @State private var host = ""
    @State private var name = ""
    @State private var testing = false
    @State private var errorText: String?
    @FocusState private var hostFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if discovery.found.isEmpty {
                        HStack(spacing: 12) {
                            if discovery.isScanning {
                                ProgressView()
                                Text("Looking for WLED lights…")
                                    .foregroundStyle(.secondary)
                            } else {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(.secondary)
                                Text("No lights found yet.")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Scan again") { scan() }
                            }
                        }
                    }
                    ForEach(discovery.found) { d in
                        let added = model.devices.contains { $0.host == d.host || ($0.mac != nil && $0.mac == d.mac) }
                        HStack(spacing: 12) {
                            Image(systemName: "lightbulb.led.fill")
                                .font(.title3)
                                .foregroundStyle(.tint)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.name).font(.body.weight(.semibold))
                                Text([d.host, d.ledCount.map { "\($0) LEDs" }, d.version.map { "v\($0)" }]
                                    .compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if added {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                    .accessibilityLabel("Added")
                            } else {
                                Button("Add") {
                                    model.addDevice(name: d.name, host: d.host, mac: d.mac)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                    }
                    if let progress = discovery.subnetProgress {
                        ProgressView(value: progress) {
                            Text("Checking every address on your Wi-Fi…").font(.footnote)
                        }
                    } else {
                        Button {
                            discovery.scanSubnet()
                        } label: {
                            Label("Scan the whole network", systemImage: "network")
                        }
                    }
                } header: {
                    Text("On your Wi-Fi")
                } footer: {
                    if discovery.permissionProblem {
                        Text("If nothing shows up, allow Local Network for Lumen in the Settings app (Privacy & Security → Local Network), then scan again.")
                    } else {
                        Text("Your phone and the light need to be on the same Wi-Fi network.")
                    }
                }

                Section {
                    TextField("IP address or name, e.g. 192.168.1.50", text: $host)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($hostFocused)
                        .submitLabel(.go)
                        .onSubmit { connect() }
                    TextField("Name (optional)", text: $name)
                    Button {
                        connect()
                    } label: {
                        HStack {
                            if testing { ProgressView().padding(.trailing, 4) }
                            Text(testing ? "Connecting…" : "Connect")
                        }
                    }
                    .disabled(host.trimmingCharacters(in: .whitespaces).isEmpty || testing)
                    if let errorText {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.footnote)
                    }
                } header: {
                    Text("Add by address")
                } footer: {
                    Text("You can find the address in your router's app, or in WLED under Config → WiFi Setup.")
                }

                Section {
                    Button {
                        model.addDemoDevice()
                        model.tab = .control
                        dismiss()
                    } label: {
                        Label("Add the demo light", systemImage: "sparkles")
                    }
                } footer: {
                    Text("A pretend light built into the app, so you can explore every feature without hardware.")
                }
            }
            .navigationTitle("Add a light")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        scan()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(discovery.isScanning)
                    .accessibilityLabel("Scan again")
                }
            }
            .onAppear { scan() }
            .onDisappear { discovery.stop() }
        }
    }

    private func scan() {
        discovery.start(knownHosts: model.devices.filter { !$0.isDemo }.map { $0.host })
    }

    private func connect() {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty, !testing else { return }
        errorText = nil
        guard let t = HTTPTransport(host: h, timeout: 5) else {
            errorText = WLEDError.badAddress.errorDescription
            return
        }
        testing = true
        Task {
            defer { testing = false }
            do {
                let info = try await WLEDClient(transport: t).fetchInfo()
                let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? (info.name ?? "Light") : name
                model.addDevice(name: finalName, host: t.host, mac: info.mac)
                model.tab = .control
                dismiss()
            } catch {
                errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                Haptics.warning()
            }
        }
    }
}

struct GroupEditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var group: DeviceGroup

    private let icons = ["square.grid.2x2.fill", "house.fill", "sofa.fill", "bed.double.fill", "fork.knife",
                         "tv.fill", "desktopcomputer", "tree.fill", "party.popper.fill", "moon.stars.fill"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Living room", text: $group.name)
                }
                Section("Icon") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 12) {
                        ForEach(icons, id: \.self) { icon in
                            Button {
                                group.iconName = icon
                                Haptics.selection()
                            } label: {
                                Image(systemName: icon)
                                    .font(.title3)
                                    .frame(width: 44, height: 44)
                                    .background(group.iconName == icon ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.07)),
                                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundStyle(group.iconName == icon ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Lights in this group") {
                    ForEach(model.devices) { d in
                        Button {
                            if let i = group.deviceIDs.firstIndex(of: d.id) {
                                group.deviceIDs.remove(at: i)
                            } else {
                                group.deviceIDs.append(d.id)
                            }
                            Haptics.selection()
                        } label: {
                            HStack {
                                Label(d.name, systemImage: d.iconName)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if group.deviceIDs.contains(d.id) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                                } else {
                                    Image(systemName: "circle").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                if model.groups.contains(where: { $0.id == group.id }) {
                    Section {
                        Button("Delete group", role: .destructive) {
                            model.deleteGroup(group.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(model.groups.contains(where: { $0.id == group.id }) ? "Edit group" : "New group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if group.name.trimmingCharacters(in: .whitespaces).isEmpty { group.name = "Group" }
                        model.saveGroup(group)
                        dismiss()
                    }
                    .disabled(group.deviceIDs.isEmpty)
                }
            }
        }
    }
}
