import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct DeviceInfoView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    @State private var webPage: IdentifiedURL?
    @State private var confirmReboot = false
    @State private var confirmRemove = false
    @State private var name = ""
    @State private var host = ""
    @State private var shareFile: IdentifiedURL?
    @State private var importing = false
    @State private var pendingRestore: Data?
    @State private var working = false
    @Environment(\.dismiss) private var dismiss

    private var info: WLEDInfo? { controller.info }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(controller.isOn ? AnyShapeStyle(controller.primaryColor.color.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)))
                            .frame(width: 56, height: 56)
                        Image(systemName: controller.device.iconName)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(controller.isOn && !controller.primaryColor.isDark ? Color.black.opacity(0.75) : Color.white)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(info?.name ?? controller.device.name).font(.title3.weight(.bold))
                        HStack(spacing: 6) {
                            StatusDot(connection: controller.connection)
                            Text(statusText).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("In this app") {
                TextField("Name", text: $name)
                    .onSubmit { model.rename(controller.device.id, to: name) }
                if !controller.device.isDemo {
                    TextField("Address", text: $host)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            var d = controller.device
                            d.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
                            model.replace(d)
                        }
                }
                Picker("Icon", selection: Binding(get: { controller.device.iconName },
                                                  set: { model.setIcon(controller.device.id, icon: $0) })) {
                    ForEach(SavedDevice.iconChoices, id: \.self) { icon in
                        Image(systemName: icon).tag(icon)
                    }
                }
                .pickerStyle(.navigationLink)
            }

            if let info {
                Section("Light") {
                    InfoRow(title: "WLED version", value: info.ver ?? "—", systemImage: "number")
                    InfoRow(title: "LEDs", value: "\(info.ledCount)", systemImage: "lightbulb.led")
                    if let m = info.matrix, let w = m.w, let h = m.h, w > 0, h > 0 {
                        InfoRow(title: "Matrix", value: "\(w) × \(h)", systemImage: "square.grid.3x3")
                    }
                    InfoRow(title: "Channels", value: channels(info), systemImage: "circle.hexagongrid")
                    if let pwr = info.leds?.pwr {
                        InfoRow(title: "Estimated power", value: powerText(pwr), systemImage: "bolt.fill")
                    }
                    if let maxp = info.leds?.maxpwr, maxp > 0 {
                        InfoRow(title: "Power limit", value: "\(maxp) mA", systemImage: "bolt.shield")
                    }
                    if let fps = info.leds?.fps {
                        InfoRow(title: "Frame rate", value: "\(fps) fps", systemImage: "speedometer")
                    }
                    InfoRow(title: "Effects / palettes", value: "\(info.fxcount ?? controller.effects.count) / \(info.palcount ?? controller.palettes.count)",
                            systemImage: "sparkles")
                }

                Section("Network") {
                    if let wifi = info.wifi {
                        InfoRow(title: "Wi-Fi signal", value: "\(wifi.signal ?? 0)% (\(wifi.rssi ?? 0) dBm)", systemImage: wifiIcon(wifi.signal ?? 0))
                        if let ch = wifi.channel { InfoRow(title: "Channel", value: "\(ch)", systemImage: "dot.radiowaves.left.and.right") }
                        if let b = wifi.bssid { InfoRow(title: "Access point", value: b, systemImage: "wifi.router") }
                    }
                    InfoRow(title: "IP address", value: info.ip ?? controller.device.host, systemImage: "network")
                    if let mac = info.mac { InfoRow(title: "MAC", value: formatMAC(mac), systemImage: "barcode") }
                    if let port = info.udpport { InfoRow(title: "Sync port", value: "\(port)", systemImage: "arrow.triangle.2.circlepath") }
                    if let ws = info.ws { InfoRow(title: "Live clients", value: ws < 0 ? "Disabled" : "\(ws)", systemImage: "person.2.wave.2") }
                }

                Section("System") {
                    if let up = info.uptime { InfoRow(title: "Uptime", value: formatUptime(up), systemImage: "clock") }
                    if let heap = info.freeheap { InfoRow(title: "Free memory", value: "\(heap / 1024) KB", systemImage: "memorychip") }
                    if let fs = info.fs, let u = fs.u, let t = fs.t, t > 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            InfoRow(title: "Storage", value: "\(u) of \(t) KB", systemImage: "internaldrive")
                            ProgressView(value: Double(u), total: Double(t))
                        }
                    }
                    if let arch = info.arch {
                        InfoRow(title: "Chip", value: [arch, info.core].compactMap { $0 }.joined(separator: " · "), systemImage: "cpu")
                    }
                    if let brand = info.brand {
                        InfoRow(title: "Build", value: [brand, info.product].compactMap { $0 }.joined(separator: " "), systemImage: "hammer")
                    }
                }
            }

            if let base = controller.webURL {
                Section {
                    webLink("Open WLED web interface", "safari", base)
                    webLink("Wi-Fi setup", "wifi", base.appendingPathComponent("settings/wifi"))
                    webLink("LED preferences (pins, count, power)", "lightbulb.led", base.appendingPathComponent("settings/leds"))
                    webLink("2D matrix setup", "square.grid.3x3", base.appendingPathComponent("settings/2D"))
                    webLink("User interface", "paintbrush", base.appendingPathComponent("settings/ui"))
                    webLink("Sync interfaces (UDP, E1.31, MQTT…)", "arrow.triangle.2.circlepath", base.appendingPathComponent("settings/sync"))
                    webLink("Time & macros", "clock.badge.checkmark", base.appendingPathComponent("settings/time"))
                    webLink("Usermods", "puzzlepiece.extension", base.appendingPathComponent("settings/um"))
                    webLink("Security & updates", "lock.shield", base.appendingPathComponent("settings/sec"))
                    webLink("Firmware update", "arrow.down.circle", base.appendingPathComponent("update"))
                } header: {
                    Text("Device settings")
                } footer: {
                    Text("These open WLED's own settings pages for hardware setup.")
                }
            }

            Section {
                Button {
                    backup(config: false)
                } label: {
                    Label("Back up presets", systemImage: "square.and.arrow.up")
                }
                if !controller.device.isDemo {
                    Button {
                        backup(config: true)
                    } label: {
                        Label("Back up settings", systemImage: "gearshape.arrow.triangle.2.circlepath")
                    }
                }
                Button {
                    importing = true
                } label: {
                    Label("Restore presets from a file…", systemImage: "square.and.arrow.down")
                }
                if working { ProgressView() }
            } header: {
                Text("Backup")
            } footer: {
                Text("Backups are saved as files you can keep in iCloud Drive or share. Settings backups include your Wi-Fi details, so keep them private.")
            }

            Section {
                Button {
                    Task { await controller.refresh(full: true) }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                if !controller.device.isDemo {
                    Button {
                        confirmReboot = true
                    } label: {
                        Label("Restart light", systemImage: "restart")
                    }
                }
                Button(role: .destructive) {
                    confirmRemove = true
                } label: {
                    Label("Remove from app", systemImage: "trash")
                }
            }
        }
        .navigationTitle(controller.device.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await controller.refresh(full: true) }
        .onAppear {
            name = controller.device.name
            host = controller.device.host
        }
        .sheet(item: $webPage) { page in
            SafariView(url: page.url).ignoresSafeArea()
        }
        .sheet(item: $shareFile) { file in
            ShareSheet(items: [file.url])
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), JSON.dict(data) != nil {
                pendingRestore = data
            } else {
                controller.toast = "That isn't a presets file."
            }
        }
        .confirmationDialog("Replace all presets on \(controller.device.name) with the ones in this file?",
                            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                            titleVisibility: .visible) {
            Button("Replace presets", role: .destructive) {
                guard let data = pendingRestore else { return }
                pendingRestore = nil
                working = true
                Task {
                    _ = await controller.restorePresets(from: data)
                    working = false
                }
            }
        }
        .toast($controller.toast)
        .confirmationDialog("Restart \(controller.device.name)?", isPresented: $confirmReboot, titleVisibility: .visible) {
            Button("Restart", role: .destructive) { controller.reboot() }
        } message: {
            Text("The light will go dark for a few seconds.")
        }
        .confirmationDialog("Remove \(controller.device.name) from Lumen?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                model.remove(controller.device.id)
                dismiss()
            }
        } message: {
            Text("The light itself isn't changed. You can add it again any time.")
        }
    }

    private var statusText: String {
        switch controller.connection {
        case .online:
            if let d = controller.lastUpdated {
                return controller.isLiveConnected ? "Live" : "Updated \(d.formatted(date: .omitted, time: .shortened))"
            }
            return "Online"
        case .connecting: return "Connecting…"
        case .offline(let msg): return msg
        }
    }

    private func backup(config: Bool) {
        working = true
        Task {
            if let url = await controller.makeBackupFile(config: config) {
                shareFile = IdentifiedURL(url: url)
            }
            working = false
        }
    }

    private func webLink(_ title: String, _ icon: String, _ url: URL) -> some View {
        Button {
            webPage = IdentifiedURL(url: url)
        } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Image(systemName: "arrow.up.right.square").foregroundStyle(.tertiary)
            }
        }
    }

    private func channels(_ info: WLEDInfo) -> String {
        var parts: [String] = []
        if info.leds?.hasRGB ?? true { parts.append("RGB") }
        if info.hasWhite { parts.append("White") }
        if info.hasCCT { parts.append("CCT") }
        return parts.joined(separator: " + ")
    }

    private func powerText(_ mA: Int) -> String {
        let watts = Double(mA) / 1000 * 5
        return "\(mA) mA · \(String(format: "%.1f", watts)) W at 5 V"
    }

    private func wifiIcon(_ signal: Int) -> String {
        signal > 66 ? "wifi" : (signal > 33 ? "wifi.exclamationmark" : "wifi.slash")
    }

    private func formatMAC(_ mac: String) -> String {
        guard mac.count == 12, !mac.contains(":") else { return mac.uppercased() }
        var out: [String] = []
        var i = mac.startIndex
        while i < mac.endIndex {
            let j = mac.index(i, offsetBy: 2)
            out.append(String(mac[i..<j]))
            i = j
        }
        return out.joined(separator: ":").uppercased()
    }

    private func formatUptime(_ s: Int) -> String {
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h \(m)m" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m \(s % 60)s"
    }
}
