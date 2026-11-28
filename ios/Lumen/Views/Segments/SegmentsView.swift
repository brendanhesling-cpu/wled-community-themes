import SwiftUI
import UIKit

struct SegmentsView: View {
    @ObservedObject var controller: DeviceController
    @State private var confirmReset = false

    var body: some View {
        List {
            Section {
                SegmentMap(controller: controller)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            } footer: {
                Text("\(controller.ledCount) LEDs · \(controller.segments.count) of \(controller.maxSegments) segments")
            }

            Section("Segments") {
                ForEach(controller.segments) { seg in
                    NavigationLink {
                        SegmentEditorView(controller: controller, segmentID: seg.id)
                    } label: {
                        SegmentRow(controller: controller, segment: seg)
                    }
                    .swipeActions(edge: .trailing) {
                        if controller.segments.count > 1 {
                            Button(role: .destructive) {
                                controller.deleteSegment(seg.id)
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            controller.updateSegment(seg.id, ["on": !seg.isOn])
                        } label: {
                            Label(seg.isOn ? "Turn off" : "Turn on", systemImage: "power")
                        }
                        .tint(.orange)
                    }
                }
                Button {
                    controller.addSegment()
                } label: {
                    Label("Add segment", systemImage: "plus.circle.fill")
                }
            }

            Section {
                Menu {
                    ForEach([2, 3, 4, 5, 6, 8, 10, 12], id: \.self) { n in
                        Button("\(n) equal parts") { controller.splitEvenly(n) }
                    }
                } label: {
                    Label("Split evenly…", systemImage: "square.split.3x1")
                }
                Button {
                    controller.selectAllSegments()
                } label: {
                    Label("Select all", systemImage: "checkmark.circle")
                }
                Button(role: .destructive) {
                    confirmReset = true
                } label: {
                    Label("Reset to one segment", systemImage: "arrow.counterclockwise")
                }
            } header: {
                Text("Quick layouts")
            }
        }
        .navigationTitle("Segments")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await controller.refresh(full: false) }
        .confirmationDialog("Merge everything back into one segment?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { controller.resetSegments() }
        }
        .toast($controller.toast)
    }
}

/// A bar showing where each segment sits along the strip.
private struct SegmentMap: View {
    @ObservedObject var controller: DeviceController

    var body: some View {
        let total = max(1, controller.ledCount)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                ForEach(controller.segments) { seg in
                    let s = CGFloat(max(0, seg.start ?? 0)) / CGFloat(total)
                    let e = CGFloat(min(total, seg.stop ?? total)) / CGFloat(total)
                    let cols = seg.colors.filter { !$0.isBlack }.map { $0.color }
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(colors: cols.count > 1 ? cols : [cols.first ?? .gray, cols.first ?? .gray],
                                             startPoint: .leading, endPoint: .trailing))
                        .opacity(seg.isOn ? 1 : 0.25)
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(seg.isSelected ? Color.primary : Color.clear, lineWidth: 2)
                        }
                        .frame(width: max(4, (e - s) * geo.size.width - 2))
                        .offset(x: s * geo.size.width + 1)
                }
            }
        }
        .frame(height: 28)
        .accessibilityHidden(true)
    }
}

private struct SegmentRow: View {
    @ObservedObject var controller: DeviceController
    var segment: Segment

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: -6) {
                ForEach(0..<3, id: \.self) { i in
                    ColorDot(color: segment.color(i), size: 20)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(segment.displayName).font(.body.weight(.semibold))
                    if segment.isSelected {
                        Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(.tint)
                    }
                    if segment.frz == true {
                        Image(systemName: "snowflake").font(.caption).foregroundStyle(.cyan)
                    }
                }
                Text("LED \(segment.start ?? 0)–\((segment.stop ?? 0) - 1) · \(controller.effectName(segment.fx))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Toggle("On", isOn: Binding(get: { segment.isOn }, set: { controller.updateSegment(segment.id, ["on": $0]) }))
                .labelsHidden()
        }
    }
}

// MARK: - Editor

struct SegmentEditorView: View {
    @ObservedObject var controller: DeviceController
    var segmentID: Int
    @State private var name = ""
    @FocusState private var nameFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private var seg: Segment? { controller.segments.first { $0.id == segmentID } }

    var body: some View {
        Group {
            if let seg {
                form(seg)
            } else {
                EmptyStateView(title: "Segment removed", message: "This segment no longer exists.", systemImage: "square.slash")
            }
        }
        .navigationTitle(seg?.displayName ?? "Segment")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = seg?.n ?? "" }
    }

    private func form(_ seg: Segment) -> some View {
        Form {
            Section {
                TextField("Name", text: $name)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit { controller.updateSegment(seg.id, ["n": name]) }
                    .onChange(of: nameFocused) { _, focused in
                        if !focused && name != (seg.n ?? "") { controller.updateSegment(seg.id, ["n": name]) }
                    }
                Toggle("On", isOn: bind(seg.isOn) { controller.updateSegment(seg.id, ["on": $0]) })
                Toggle("Selected (receives changes)", isOn: bind(seg.isSelected) { controller.updateSegment(seg.id, ["sel": $0]) })
                Toggle("Freeze animation", isOn: bind(seg.frz ?? false) { controller.updateSegment(seg.id, ["frz": $0]) })
            }

            Section("Brightness") {
                PillSlider(title: "Segment brightness", systemImage: "sun.min.fill", value: Double(seg.bri ?? 255),
                           range: 0...255, height: 40, format: { AppSettings.formatBrightness(Int($0)) }) { v, final in
                    controller.updateSegment(seg.id, ["bri": Int(v)], final: final)
                }
                .listRowSeparator(.hidden)
                if controller.hasCCT {
                    PillSlider(title: "White temperature", value: Double(seg.cct ?? 127), range: 0...255,
                               trackGradient: Gradient(colors: [RGBW.kelvin(2200).color, .white, RGBW.kelvin(8000).color]),
                               format: { "\(Int(2700 + $0 / 255 * 3800))K" }) { v, final in
                        controller.updateSegment(seg.id, ["cct": Int(v)], final: final)
                    }
                }
            }

            Section {
                numberRow("Start", value: seg.start ?? 0, range: 0...max(0, controller.ledCount - 1)) {
                    controller.updateSegment(seg.id, ["start": $0, "stop": max($0 + 1, seg.stop ?? controller.ledCount)])
                }
                numberRow("Stop", value: seg.stop ?? controller.ledCount, range: 1...max(1, controller.ledCount)) {
                    controller.updateSegment(seg.id, ["start": min(seg.start ?? 0, $0 - 1), "stop": $0])
                }
                if controller.is2D {
                    numberRow("Start row", value: seg.startY ?? 0, range: 0...max(0, (controller.info?.matrix?.h ?? 1) - 1)) {
                        controller.updateSegment(seg.id, ["startY": $0])
                    }
                    numberRow("Stop row", value: seg.stopY ?? (controller.info?.matrix?.h ?? 1), range: 1...max(1, controller.info?.matrix?.h ?? 1)) {
                        controller.updateSegment(seg.id, ["stopY": $0])
                    }
                }
                numberRow("Grouping", value: seg.grp ?? 1, range: 1...255) { controller.updateSegment(seg.id, ["grp": $0]) }
                numberRow("Spacing", value: seg.spc ?? 0, range: 0...255) { controller.updateSegment(seg.id, ["spc": $0]) }
                numberRow("Offset", value: seg.of ?? 0, range: -max(1, seg.length)...max(1, seg.length)) {
                    controller.updateSegment(seg.id, ["of": $0])
                }
            } header: {
                Text("Range & layout")
            } footer: {
                Text("Grouping lights LEDs in blocks; spacing skips LEDs between blocks; offset shifts the effect along the segment.")
            }

            Section("Direction") {
                Toggle("Reverse", isOn: bind(seg.rev ?? false) { controller.updateSegment(seg.id, ["rev": $0]) })
                Toggle("Mirror", isOn: bind(seg.mi ?? false) { controller.updateSegment(seg.id, ["mi": $0]) })
                if controller.is2D {
                    Toggle("Reverse vertically", isOn: bind(seg.rY ?? false) { controller.updateSegment(seg.id, ["rY": $0]) })
                    Toggle("Mirror vertically", isOn: bind(seg.mY ?? false) { controller.updateSegment(seg.id, ["mY": $0]) })
                    Toggle("Transpose (swap X and Y)", isOn: bind(seg.tp ?? false) { controller.updateSegment(seg.id, ["tp": $0]) })
                }
            }

            if controller.is2D {
                Section {
                    Picker("1D effects on 2D", selection: bind(seg.m12 ?? 0) { controller.updateSegment(seg.id, ["m12": $0]) }) {
                        Text("Pixels").tag(0)
                        Text("Bar").tag(1)
                        Text("Arc").tag(2)
                        Text("Corner").tag(3)
                    }
                } footer: {
                    Text("How a 1D effect is stretched across a matrix.")
                }
            }

            Section {
                Picker("Effect", selection: bind(seg.fx ?? 0) { id in
                    var fields: [String: Any] = ["fx": id]
                    if AppSettings.applyEffectDefaults { fields["fxdef"] = true }
                    controller.updateSegment(seg.id, fields)
                }) {
                    ForEach(controller.effects) { e in Text(e.name).tag(e.id) }
                }
                .pickerStyle(.navigationLink)
                Picker("Palette", selection: bind(seg.pal ?? 0) { controller.updateSegment(seg.id, ["pal": $0]) }) {
                    ForEach(controller.palettes) { p in Text(p.name).tag(p.id) }
                }
                .pickerStyle(.navigationLink)
                if controller.effects.first(where: { $0.id == seg.fx })?.meta.isAudioReactive == true {
                    Picker("Sound simulation", selection: bind(seg.si ?? 0) { controller.updateSegment(seg.id, ["si": $0]) }) {
                        Text("BeatSin").tag(0)
                        Text("We Will Rock You").tag(1)
                        Text("10/3").tag(2)
                        Text("14/3").tag(3)
                    }
                }
            } header: {
                Text("Effect for this segment")
            }

            Section("Colors") {
                ForEach(0..<3, id: \.self) { i in
                    ColorPicker(EffectMeta.defaultColorLabels[i], selection: Binding(get: { seg.color(i).color }, set: { c in
                        let ui = UIColor(c)
                        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
                        var cols: [Any] = [[Int](), [Int](), [Int]()]
                        cols[i] = RGBW(r: Int(r * 255), g: Int(g * 255), b: Int(b * 255), w: seg.color(i).w).array(includeWhite: controller.hasWhite)
                        controller.updateSegment(seg.id, ["col": cols])
                    }), supportsOpacity: false)
                }
            }

            if controller.segments.count > 1 {
                Section {
                    Button("Delete segment", role: .destructive) {
                        controller.deleteSegment(seg.id)
                        dismiss()
                    }
                }
            }
        }
    }

    private func bind<T>(_ value: T, set: @escaping (T) -> Void) -> Binding<T> {
        Binding(get: { value }, set: set)
    }

    private func numberRow(_ title: String, value: Int, range: ClosedRange<Int>, set: @escaping (Int) -> Void) -> some View {
        Stepper(value: Binding(get: { value }, set: { set(min(range.upperBound, max(range.lowerBound, $0))) }), in: range) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}
