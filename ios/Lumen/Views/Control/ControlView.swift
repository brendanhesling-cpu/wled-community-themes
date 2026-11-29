import SwiftUI
import UIKit

struct ControlView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    @State private var showInfo = false
    @State private var showPalettes = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                OfflineBanner(controller: controller)
                HeroCard(controller: controller, showPalettes: $showPalettes)
                ColorCard(controller: controller)
                EffectCard(controller: controller, showPalettes: $showPalettes)
                SegmentsCard(controller: controller)
                TimingCard(controller: controller)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { AmbientBackground(controller: controller) }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                DeviceSwitcher(controller: controller)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showInfo = true
                } label: {
                    Image(systemName: "info.circle")
                }
                .accessibilityLabel("Light details")
            }
        }
        .refreshable { await controller.refresh(full: true) }
        .sheet(isPresented: $showInfo) {
            NavigationStack {
                DeviceInfoView(controller: controller)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showInfo = false }
                        }
                    }
            }
            .environmentObject(model)
        }
        .sheet(isPresented: $showPalettes) {
            NavigationStack {
                PaletteListView(controller: controller, compact: true)
                    .navigationTitle("Palette")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showPalettes = false }
                        }
                    }
            }
            .environmentObject(model)
            .presentationDetents([.medium, .large])
        }
        .toast($controller.toast)
    }
}

// MARK: - Hero

private struct HeroCard: View {
    enum Tool: String, Identifiable {
        case music, camera, palette, copy
        var id: String { rawValue }
    }

    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    @ObservedObject private var music = MusicEngine.shared
    @Binding var showPalettes: Bool
    @State private var tool: Tool?

    var body: some View {
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(controller.isOn ? (controller.currentEffect?.name ?? "Solid") : "Off")
                            .font(.title2.weight(.bold))
                            .lineLimit(1)
                            .contentTransition(.opacity)
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    PowerButton(isOn: controller.isOn) { controller.togglePower() }
                }

                LivePreviewView(controller: controller, height: 30)

                PillSlider(title: "Brightness", systemImage: "sun.max.fill",
                           value: Double(controller.brightness), range: 1...255, height: 52,
                           format: { AppSettings.formatBrightness(Int($0)) }) { v, final in
                    controller.setBrightness(Int(v), final: final)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ToggleTile(title: "Sleep", systemImage: "moon.zzz.fill", isOn: controller.state?.nl?.on ?? false) {
                        let on = !(controller.state?.nl?.on ?? false)
                        controller.setNightlight(on: on)
                        Haptics.tap()
                    }
                    ToggleTile(title: "Sync", systemImage: "arrow.triangle.2.circlepath", isOn: controller.state?.udpn?.send ?? false) {
                        controller.setSync(send: !(controller.state?.udpn?.send ?? false))
                        Haptics.tap()
                    }
                    ToggleTile(title: "Shuffle", systemImage: "shuffle", isOn: false) {
                        controller.randomEffect()
                    }
                    ToggleTile(title: "Colors", systemImage: "dice.fill", isOn: false) {
                        controller.randomColors()
                        Haptics.tap()
                    }
                    ToggleTile(title: "Music", systemImage: "waveform", isOn: music.isRunning) { tool = .music }
                    ToggleTile(title: "Camera", systemImage: "camera.fill", isOn: false) { tool = .camera }
                    ToggleTile(title: "Palette", systemImage: "swatchpalette.fill", isOn: false) { tool = .palette }
                    ToggleTile(title: "Copy", systemImage: "square.on.square", isOn: false) { tool = .copy }
                        .disabled(model.devices.count < 2)
                }
            }
        }
        .sheet(item: $tool) { t in
            Group {
                switch t {
                case .music: MusicView(controller: controller)
                case .camera: CameraColorView(controller: controller)
                case .palette: PaletteStudioView(controller: controller)
                case .copy: CopyLookView(controller: controller)
                }
            }
            .environmentObject(model)
        }
        .onReceive(NotificationCenter.default.publisher(for: .lumenQuickAction)) { note in
            if (note.object as? String) == "lumen.music" { tool = .music }
        }
        .onAppear {
            if QuickActionInbox.pending == "lumen.music" {
                QuickActionInbox.pending = nil
                tool = .music
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let p = controller.currentPreset { parts.append(p.name) }
        if controller.currentMeta.usesPalette, let pal = controller.currentPalette { parts.append(pal.name) }
        if parts.isEmpty { parts.append("\(controller.ledCount) LEDs") }
        return parts.joined(separator: " · ")
    }
}

struct PowerButton: View {
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "power")
                .font(.system(size: 24, weight: .bold))
                .frame(width: 62, height: 62)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .background {
                    Circle().fill(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.1)))
                }
                .overlay {
                    Circle().strokeBorder(.white.opacity(isOn ? 0.35 : 0), lineWidth: 1)
                }
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: isOn)
        .accessibilityLabel(isOn ? "Turn off" : "Turn on")
    }
}

// MARK: - Color

private struct ColorCard: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    @State private var hexText = ""
    @State private var showFine = false
    @State private var pickerColor = Color.white
    @FocusState private var hexFocused: Bool

    private var slot: Int { controller.selectedColorSlot }
    private var color: RGBW { controller.mainSegment?.color(slot) ?? .black }
    private var labels: [String?] { controller.currentMeta.colorSlots }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                CardHeader("Color", systemImage: "paintpalette.fill") {
                    Menu {
                        Section("Fill colors 2 and 3") {
                            ForEach(ColorHarmony.allCases) { h in
                                Button {
                                    let base = controller.mainSegment?.color(0) ?? .white
                                    controller.setColors([base] + h.companions(for: base))
                                    Haptics.tap()
                                } label: {
                                    Label(h.title, systemImage: h.systemImage)
                                }
                            }
                        }
                        Button {
                            controller.randomColors()
                        } label: {
                            Label("Surprise me", systemImage: "dice")
                        }
                        Button {
                            let c = controller.mainSegment?.colors ?? []
                            if c.count == 3 { controller.setColors([c[1], c[0], c[2]]) }
                        } label: {
                            Label("Swap 1 and 2", systemImage: "arrow.left.arrow.right")
                        }
                    } label: {
                        Image(systemName: "wand.and.stars")
                            .font(.headline)
                    }
                    .accessibilityLabel("Color ideas")
                }

                slotPicker

                ColorWheel(hue: color.hsv.h, saturation: color.hsv.s) { h, s, final in
                    var v = color.hsv.v
                    if v < 0.05 { v = 1 }
                    let next = RGBW(hsv: HSV(h: h, s: s, v: v), w: color.w)
                    controller.setColor(next, slot: slot, final: final)
                    if final { model.rememberColor(next) }
                }
                .frame(maxWidth: 300)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)

                PillSlider(title: "Color level", value: color.hsv.v * 100, range: 0...100,
                           trackGradient: Gradient(colors: [.black, RGBW(hsv: HSV(h: color.hsv.h, s: color.hsv.s, v: 1)).color]),
                           format: { "\(Int($0))%" }) { v, final in
                    var hsv = color.hsv
                    hsv.v = v / 100
                    controller.setColor(RGBW(hsv: hsv, w: color.w), slot: slot, final: final)
                }

                if controller.hasWhite {
                    PillSlider(title: "White channel", systemImage: "lightbulb.fill", value: Double(color.w),
                               range: 0...255, tint: Color(red: 1, green: 0.93, blue: 0.82),
                               format: { "\(Int($0 / 2.55))%" }) { v, final in
                        var c = color
                        c.w = Int(v)
                        controller.setColor(c, slot: slot, final: final)
                    }
                }

                if controller.hasCCT {
                    PillSlider(title: "White temperature", value: Double(controller.mainSegment?.cct ?? 127), range: 0...255,
                               trackGradient: Gradient(colors: [RGBW.kelvin(2200).color, .white, RGBW.kelvin(8000).color]),
                               format: { "\(Int(2700 + $0 / 255 * 3800))K" }) { v, final in
                        controller.setSegmentValue("cct", Int(v), final: final)
                    }
                }

                hexRow

                swatches

                DisclosureGroup(isExpanded: $showFine) {
                    VStack(spacing: 12) {
                        channelSlider("Red", value: color.r, tint: .red) { var c = color; c.r = $0; return c }
                        channelSlider("Green", value: color.g, tint: .green) { var c = color; c.g = $0; return c }
                        channelSlider("Blue", value: color.b, tint: .blue) { var c = color; c.b = $0; return c }
                    }
                    .padding(.top, 10)
                } label: {
                    Label("Fine tune (RGB)", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
        .onAppear { hexText = color.hex }
        .onChange(of: color) { _, c in if !hexFocused { hexText = c.hex } }
    }

    private var slotPicker: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { i in
                let c = controller.mainSegment?.color(i) ?? .black
                let label = (i < labels.count ? labels[i] : nil)
                Button {
                    controller.selectedColorSlot = i
                    Haptics.selection()
                } label: {
                    HStack(spacing: 8) {
                        ColorDot(color: c, size: 24, selected: false)
                        Text(label ?? EffectMeta.defaultColorLabels[i])
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(slot == i ? AnyShapeStyle(Color.primary.opacity(0.14)) : AnyShapeStyle(Color.primary.opacity(0.05)),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(slot == i ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.clear), lineWidth: 2)
                    }
                    .opacity(label == nil ? 0.45 : 1)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var hexRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                Text("#").foregroundStyle(.secondary)
                TextField("FF8800", text: $hexText)
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($hexFocused)
                    .submitLabel(.done)
                    .onSubmit(applyHex)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            ColorPicker("System color picker", selection: Binding(get: { color.color }, set: { newValue in
                let ui = UIColor(newValue)
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                ui.getRed(&r, green: &g, blue: &b, alpha: &a)
                let c = RGBW(r: Int(r * 255), g: Int(g * 255), b: Int(b * 255), w: color.w)
                controller.setColor(c, slot: slot, final: true)
            }), supportsOpacity: false)
            .labelsHidden()

            Button {
                model.toggleFavorite(color: color)
            } label: {
                Image(systemName: model.favoriteColors.contains(color) ? "star.fill" : "star")
                    .font(.title3)
            }
            .accessibilityLabel("Favorite color")

            Button {
                if let s = UIPasteboard.general.string, let c = RGBW(hex: s) {
                    controller.setColor(c, slot: slot, final: true)
                    Haptics.success()
                } else {
                    controller.toast = "Clipboard doesn't contain a hex color."
                }
            } label: {
                Image(systemName: "doc.on.clipboard")
                    .font(.title3)
            }
            .accessibilityLabel("Paste color")
        }
    }

    private var swatches: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.favoriteColors.isEmpty {
                Text("Favorites").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                SwatchRow(colors: model.favoriteColors, selected: color, onPick: pick) { c in
                    model.toggleFavorite(color: c)
                }
            }
            if !model.recentColors.isEmpty {
                Text("Recent").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                SwatchRow(colors: model.recentColors, selected: color, onPick: pick)
            }
            Text("Colors").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            SwatchRow(colors: Swatches.basics, selected: color, onPick: pick)
            Text("Whites").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Swatches.whites.indices, id: \.self) { i in
                        let name = Swatches.whites[i].0
                        let c = Swatches.whites[i].1
                        Button {
                            if controller.hasWhite {
                                // Use the dedicated white LEDs for whites when the strip has them.
                                pick(RGBW(r: c.r / 4, g: c.g / 4, b: c.b / 4, w: 255))
                            } else {
                                pick(c)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Circle().fill(c.color).frame(width: 16, height: 16)
                                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.15)))
                                Text(name).font(.footnote.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func pick(_ c: RGBW) {
        controller.setColor(c, slot: slot, final: true)
        model.rememberColor(c)
    }

    private func applyHex() {
        if let c = RGBW(hex: hexText) {
            var next = c
            next.w = color.w
            controller.setColor(next, slot: slot, final: true)
            model.rememberColor(next)
        } else {
            hexText = color.hex
            Haptics.warning()
        }
    }

    private func channelSlider(_ title: String, value: Int, tint: Color, make: @escaping (Int) -> RGBW) -> some View {
        PillSlider(title: title, value: Double(value), range: 0...255, tint: tint, height: 34) { v, final in
            controller.setColor(make(Int(v)), slot: slot, final: final)
        }
    }
}

// MARK: - Effect

private struct EffectCard: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    @Binding var showPalettes: Bool

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                CardHeader("Effect", systemImage: "sparkles") {
                    Button {
                        model.tab = .effects
                    } label: {
                        Text("Browse")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                let favorites = controller.effects.filter { model.favoriteEffects.contains($0.name) }
                if !favorites.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(favorites) { e in
                                Chip(title: e.name, systemImage: "star.fill", isOn: controller.mainSegment?.fx == e.id) {
                                    controller.setEffect(e.id)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                EffectControls(controller: controller, showPalettes: $showPalettes)
            }
        }
    }
}

/// Sliders, options and palette for the current effect (driven by WLED's metadata).
struct EffectControls: View {
    @ObservedObject var controller: DeviceController
    @Binding var showPalettes: Bool

    var body: some View {
        let meta = controller.currentMeta
        let seg = controller.mainSegment
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.currentEffect?.name ?? "Solid")
                        .font(.headline)
                    HStack(spacing: 6) {
                        if meta.is2D { Badge(text: "2D", systemImage: "square.grid.3x3.fill") }
                        if meta.volumeReactive { Badge(text: "Volume", systemImage: "waveform") }
                        if meta.frequencyReactive { Badge(text: "Frequency", systemImage: "chart.bar.fill") }
                    }
                }
                Spacer()
                Button {
                    controller.randomEffect()
                } label: {
                    Image(systemName: "shuffle")
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Random effect")
            }

            if meta.sliders.isEmpty && meta.toggles.isEmpty {
                Text("This effect has no extra settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            ForEach(meta.sliders) { s in
                let maxValue: Double = s.key == "c3" ? 31 : 255
                PillSlider(title: s.label, systemImage: icon(for: s.key),
                           value: Double(seg?.int(for: s.key) ?? (s.key == "c3" ? 16 : 128)),
                           range: 0...maxValue, height: 40,
                           format: { "\(Int(($0 / maxValue * 100).rounded()))%" }) { v, final in
                    controller.setSegmentValue(s.key, Int(v), final: final)
                }
            }

            ForEach(meta.toggles) { t in
                Toggle(isOn: Binding(get: { seg?.bool(for: t.key) ?? false },
                                     set: { controller.setSegmentOption(t.key, $0) })) {
                    Text(t.label).font(.subheadline.weight(.medium))
                }
            }

            if meta.usesPalette {
                Button {
                    showPalettes = true
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Palette").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            Spacer()
                            Text(controller.currentPalette?.name ?? "Default")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.tertiary)
                        }
                        GradientBar(gradient: paletteGradient, height: 14)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var paletteGradient: Gradient {
        let slots = controller.mainSegment?.colors ?? []
        return controller.currentPalette?.gradient?.gradient(slots: slots)
            ?? Gradient(colors: slots.map { $0.color })
    }

    private func icon(for key: String) -> String {
        switch key {
        case "sx": return "speedometer"
        case "ix": return "flame.fill"
        default: return "dial.medium.fill"
        }
    }
}

struct Badge: View {
    var text: String
    var systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.08), in: Capsule())
            .foregroundStyle(.secondary)
    }
}

// MARK: - Segments summary

private struct SegmentsCard: View {
    @ObservedObject var controller: DeviceController

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader("Segments", systemImage: "square.split.3x1.fill") {
                    NavigationLink {
                        SegmentsView(controller: controller)
                    } label: {
                        Text("Manage")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                Text("Changes above apply to the selected segments. Tap to include or exclude; touch and hold to pick just one.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Chip(title: "All", systemImage: "checkmark.circle", isOn: controller.segments.allSatisfy { $0.isSelected }) {
                            controller.selectAllSegments()
                        }
                        ForEach(controller.segments) { seg in
                            Chip(title: seg.displayName, systemImage: seg.isOn ? "circle.fill" : "circle", isOn: seg.isSelected) {
                                controller.selectSegment(seg.id, exclusive: false)
                            }
                            .contextMenu {
                                Button {
                                    controller.selectSegment(seg.id, exclusive: true)
                                } label: {
                                    Label("Select only this segment", systemImage: "scope")
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

// MARK: - Timing, nightlight & sync

private struct TimingCard: View {
    @ObservedObject var controller: DeviceController

    private var liveTitle: String {
        guard controller.info?.live == true else { return "Live override on" }
        if let source = controller.info?.lm, !source.isEmpty { return "Receiving live data (\(source))" }
        return "Receiving live data"
    }

    var body: some View {
        let nl = controller.state?.nl
        Card {
            VStack(alignment: .leading, spacing: 16) {
                CardHeader("Timing & sync", systemImage: "timer")

                PillSlider(title: "Transition", systemImage: "wind",
                           value: Double(controller.state?.transition ?? 7) / 10, range: 0...10, step: 0.1, height: 40,
                           format: { String(format: "%.1fs", $0) }) { v, final in
                    if final { controller.setTransition(tenths: Int((v * 10).rounded())) }
                }

                Divider()

                Toggle(isOn: Binding(get: { nl?.on ?? false }, set: { controller.setNightlight(on: $0) })) {
                    Label("Sleep timer", systemImage: "moon.zzz.fill")
                        .font(.subheadline.weight(.semibold))
                }
                if let rem = nl?.rem, rem > 0, nl?.on == true {
                    Text("Ends in \(rem / 60) min \(rem % 60) s")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                PillSlider(title: "Duration", value: Double(nl?.dur ?? 60), range: 1...255, height: 36,
                           format: { "\(Int($0)) min" }) { v, final in
                    if final { controller.setNightlight(on: nl?.on ?? false, minutes: Int(v)) }
                }
                PillSlider(title: "Fade to brightness", value: Double(nl?.tbri ?? 0), range: 0...255, height: 36,
                           format: { AppSettings.formatBrightness(Int($0)) }) { v, final in
                    if final { controller.setNightlight(on: nl?.on ?? false, targetBrightness: Int(v)) }
                }
                Picker("Mode", selection: Binding(get: { NightlightMode(rawValue: nl?.mode ?? 1) ?? .fade },
                                                  set: { controller.setNightlight(on: nl?.on ?? false, mode: $0) })) {
                    ForEach(NightlightMode.allCases) { m in
                        Label(m.title, systemImage: m.systemImage).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                Divider()

                Toggle(isOn: Binding(get: { controller.state?.udpn?.send ?? false }, set: { controller.setSync(send: $0) })) {
                    Label("Send to synced lights", systemImage: "dot.radiowaves.right")
                        .font(.subheadline.weight(.semibold))
                }
                Toggle(isOn: Binding(get: { controller.state?.udpn?.recv ?? false }, set: { controller.setSync(receive: $0) })) {
                    Label("Follow synced lights", systemImage: "dot.radiowaves.left.and.right")
                        .font(.subheadline.weight(.semibold))
                }

                if (controller.state?.lor ?? 0) > 0 || controller.info?.live == true {
                    Divider()
                    HStack {
                        Label(liveTitle, systemImage: "antenna.radiowaves.left.and.right")
                            .font(.subheadline)
                        Spacer()
                        Button("Release") { controller.releaseLiveOverride() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }
        }
    }
}
