import SwiftUI
import UIKit

struct PresetsView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case presets = "Presets", playlists = "Playlists"
        var id: String { rawValue }
    }

    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    @State private var mode: Mode = .presets
    @State private var query = ""
    @State private var showSave = false
    @State private var renaming: WLEDPreset?
    @State private var overwriting: WLEDPreset?
    @State private var deleting: WLEDPreset?
    @State private var editingPlaylist: PlaylistDraft?

    private var presets: [WLEDPreset] {
        let list = controller.presets.filter { mode == .presets ? !$0.isPlaylist : $0.isPlaylist }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return list }
        return list.filter { $0.name.localizedCaseInsensitiveContains(q) || String($0.id) == q }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Show", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if controller.isPlaylistRunning {
                    playlistBanner
                }

                if presets.isEmpty {
                    EmptyStateView(
                        title: mode == .presets ? "No presets yet" : "No playlists yet",
                        message: mode == .presets
                            ? "Set up a look you love, then save it here so you can come back to it in one tap."
                            : "Playlists cycle through your presets automatically, like a slideshow for your lights.",
                        systemImage: mode == .presets ? "square.stack.3d.up" : "list.bullet.rectangle",
                        actionTitle: mode == .presets ? "Save current look" : "New playlist") {
                        if mode == .presets { showSave = true } else { newPlaylist() }
                    }
                } else if mode == .presets {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
                        ForEach(presets) { p in
                            PresetTile(preset: p, isCurrent: controller.state?.ps == p.id) {
                                controller.loadPreset(p.id)
                            }
                            .contextMenu { menu(for: p) }
                        }
                    }
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(presets) { p in
                            PlaylistRow(preset: p, controller: controller, isCurrent: controller.state?.pl == p.id) {
                                controller.loadPreset(p.id)
                            } onEdit: {
                                editingPlaylist = PlaylistDraft(id: p.id, name: p.name, quickLabel: p.quickLabel ?? "",
                                                                definition: p.playlist ?? PlaylistDefinition(), isNew: false)
                            }
                            .contextMenu { menu(for: p) }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background { AmbientBackground(controller: controller) }
        .navigationTitle(mode.rawValue)
        .searchable(text: $query, prompt: "Search by name or number")
        .refreshable { await controller.reloadPresets() }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                DeviceSwitcher(controller: controller)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showSave = true
                    } label: {
                        Label("Save current look", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        newPlaylist()
                    } label: {
                        Label("New playlist", systemImage: "list.bullet.rectangle")
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add")
            }
        }
        .sheet(isPresented: $showSave) {
            SavePresetView(controller: controller, existing: nil)
        }
        .sheet(item: $renaming) { p in
            RenamePresetView(controller: controller, preset: p)
        }
        .sheet(item: $editingPlaylist) { draft in
            PlaylistEditorView(controller: controller, draft: draft)
        }
        .confirmationDialog("Replace “\(overwriting?.name ?? "")” with what the light is showing now?",
                            isPresented: Binding(get: { overwriting != nil }, set: { if !$0 { overwriting = nil } }),
                            titleVisibility: .visible) {
            Button("Replace preset", role: .destructive) {
                if let p = overwriting {
                    controller.savePreset(id: p.id, name: p.name, quickLabel: p.quickLabel ?? "",
                                          includeBrightness: true, saveBounds: true, selectedOnly: false)
                }
                overwriting = nil
            }
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let p = deleting { controller.deletePreset(p.id) }
                deleting = nil
            }
        } message: {
            Text("This removes it from the light itself.")
        }
    }

    private var playlistBanner: some View {
        Card(padding: 14) {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(.tint)
                    .symbolEffect(.pulse, options: .repeating)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Playlist running").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(controller.presets.first { $0.id == controller.state?.pl }?.name ?? "Playlist")
                        .font(.headline)
                }
                Spacer()
                Button {
                    controller.nextPlaylistItem()
                } label: {
                    Label("Next", systemImage: "forward.fill")
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    @ViewBuilder
    private func menu(for p: WLEDPreset) -> some View {
        Button {
            controller.loadPreset(p.id)
        } label: { Label("Load", systemImage: "play.fill") }
        if p.isPlaylist {
            Button {
                editingPlaylist = PlaylistDraft(id: p.id, name: p.name, quickLabel: p.quickLabel ?? "",
                                                definition: p.playlist ?? PlaylistDefinition(), isNew: false)
            } label: { Label("Edit playlist", systemImage: "pencil") }
        } else {
            Button {
                renaming = p
            } label: { Label("Rename", systemImage: "pencil") }
            Button {
                overwriting = p
            } label: { Label("Replace with current look", systemImage: "arrow.triangle.2.circlepath") }
        }
        Button {
            UIPasteboard.general.string = "\(p.id)"
        } label: { Label("Copy number (\(p.id))", systemImage: "number") }
        Divider()
        Button(role: .destructive) {
            deleting = p
        } label: { Label("Delete", systemImage: "trash") }
    }

    private func newPlaylist() {
        var def = PlaylistDefinition()
        def.entries = controller.presets.filter { !$0.isPlaylist }.prefix(3).map {
            PlaylistDefinition.Entry(presetID: $0.id, duration: 60, transition: 1)
        }
        editingPlaylist = PlaylistDraft(id: controller.nextFreePresetID, name: "", quickLabel: "", definition: def, isNew: true)
    }
}

private struct PresetTile: View {
    var preset: WLEDPreset
    var isCurrent: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.08)))
                        .frame(height: 64)
                    Text(symbol)
                        .font(preset.quickLabel == nil ? Font.title2.weight(.bold) : Font.largeTitle)
                        .foregroundStyle(isCurrent ? Color.white : Color.primary)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                }
                Text(preset.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Text("#\(preset.id)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(preset.name)
    }

    private var symbol: String {
        if let q = preset.quickLabel, !q.isEmpty { return q }
        let words = preset.name.split(separator: " ")
        let initials = words.prefix(2).compactMap { $0.first }.map(String.init).joined()
        return initials.isEmpty ? "\(preset.id)" : initials.uppercased()
    }
}

private struct PlaylistRow: View {
    var preset: WLEDPreset
    @ObservedObject var controller: DeviceController
    var isCurrent: Bool
    var onPlay: () -> Void
    var onEdit: () -> Void

    var body: some View {
        let def = preset.playlist ?? PlaylistDefinition()
        let total = def.entries.reduce(0) { $0 + $1.duration }
        HStack(spacing: 12) {
            Button(action: onPlay) {
                Image(systemName: isCurrent ? "speaker.wave.2.fill" : "play.fill")
                    .font(.title3)
                    .frame(width: 48, height: 48)
                    .foregroundStyle(.white)
                    .background(.tint, in: Circle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Play \(preset.name)")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let q = preset.quickLabel { Text(q) }
                    Text(preset.name).font(.headline).lineLimit(1)
                }
                Text("\(def.entries.count) presets · \(formatDuration(total))\(def.repeatCount == 0 ? " · loops" : " · ×\(def.repeatCount)")\(def.shuffle ? " · shuffled" : "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Edit", action: onEdit)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.clear), lineWidth: 2)
        }
    }
}

func formatDuration(_ seconds: Double) -> String {
    let s = Int(seconds.rounded())
    if s < 60 { return "\(s)s" }
    if s < 3600 { return s % 60 == 0 ? "\(s / 60) min" : "\(s / 60)m \(s % 60)s" }
    return "\(s / 3600)h \((s % 3600) / 60)m"
}

// MARK: - Save / rename

struct SavePresetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: DeviceController
    var existing: WLEDPreset?

    @State private var name = ""
    @State private var quickLabel = ""
    @State private var presetID = 1
    @State private var includeBrightness = true
    @State private var saveBounds = true
    @State private var selectedOnly = false

    private let emojis = ["✨", "🔥", "🌊", "🌈", "🌙", "☀️", "🎉", "🕯️", "🎄", "🎃", "❤️", "💜", "💙", "💚", "🧡", "🎮", "📺", "🛋️", "🛏️", "🍿"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Movie night", text: $name)
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40))], spacing: 10) {
                        ForEach(emojis, id: \.self) { e in
                            Button {
                                quickLabel = quickLabel == e ? "" : e
                                Haptics.selection()
                            } label: {
                                Text(e)
                                    .font(.title2)
                                    .frame(width: 42, height: 42)
                                    .background(quickLabel == e ? Color.primary.opacity(0.15) : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(quickLabel == e ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.clear), lineWidth: 2)
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    TextField("Or type a short label", text: $quickLabel)
                } header: {
                    Text("Quick label")
                } footer: {
                    Text("Shown on the preset tile and in WLED's quick-load bar.")
                }
                Section {
                    Stepper(value: $presetID, in: 1...250) {
                        HStack {
                            Text("Preset number")
                            Spacer()
                            Text("\(presetID)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    if controller.presets.contains(where: { $0.id == presetID }) {
                        Label("This will replace “\(controller.presets.first { $0.id == presetID }?.name ?? "")”.",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.footnote)
                    }
                }
                Section {
                    Toggle("Include brightness", isOn: $includeBrightness)
                    Toggle("Save segment layout", isOn: $saveBounds)
                    Toggle("Only selected segments", isOn: $selectedOnly)
                } header: {
                    Text("What to save")
                } footer: {
                    Text("Segment layout remembers where each segment starts and stops.")
                }
            }
            .navigationTitle("Save preset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        controller.savePreset(id: presetID, name: n.isEmpty ? "Preset \(presetID)" : n,
                                              quickLabel: quickLabel, includeBrightness: includeBrightness,
                                              saveBounds: saveBounds, selectedOnly: selectedOnly)
                        dismiss()
                    }
                }
            }
            .onAppear {
                presetID = existing?.id ?? controller.nextFreePresetID
                name = existing?.name ?? ""
                quickLabel = existing?.quickLabel ?? ""
            }
        }
    }
}

struct RenamePresetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: DeviceController
    var preset: WLEDPreset
    @State private var name = ""
    @State private var quickLabel = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") { TextField("Name", text: $name) }
                Section("Quick label") { TextField("Emoji or short text", text: $quickLabel) }
                Section {
                    Text("Renaming keeps the preset's colors and effects exactly as they are.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Rename preset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        controller.renamePreset(preset, name: name.isEmpty ? preset.name : name, quickLabel: quickLabel)
                        dismiss()
                    }
                }
            }
            .onAppear {
                name = preset.name
                quickLabel = preset.quickLabel ?? ""
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Playlist editor

struct PlaylistDraft: Identifiable {
    var id: Int
    var name: String
    var quickLabel: String
    var definition: PlaylistDefinition
    var isNew: Bool
}

struct PlaylistEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: DeviceController
    @State var draft: PlaylistDraft

    private var presetChoices: [WLEDPreset] { controller.presets.filter { !$0.isPlaylist } }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Evening cycle", text: $draft.name)
                    TextField("Quick label (emoji)", text: $draft.quickLabel)
                }
                Section {
                    if draft.definition.entries.isEmpty {
                        Text("Add presets to play them one after another.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach($draft.definition.entries) { $entry in
                        VStack(alignment: .leading, spacing: 10) {
                            Picker("Preset", selection: $entry.presetID) {
                                ForEach(presetChoices) { p in
                                    Text("\(p.quickLabel.map { $0 + " " } ?? "")\(p.name)").tag(p.id)
                                }
                            }
                            Stepper(value: $entry.duration, in: 1...3600, step: entry.duration < 60 ? 5 : 30) {
                                HStack {
                                    Text("Stay for")
                                    Spacer()
                                    Text(formatDuration(entry.duration)).monospacedDigit().foregroundStyle(.secondary)
                                }
                            }
                            Stepper(value: $entry.transition, in: 0...60, step: 0.5) {
                                HStack {
                                    Text("Fade in")
                                    Spacer()
                                    Text(String(format: "%.1fs", entry.transition)).monospacedDigit().foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { draft.definition.entries.remove(atOffsets: $0) }
                    .onMove { draft.definition.entries.move(fromOffsets: $0, toOffset: $1) }

                    Menu {
                        ForEach(presetChoices) { p in
                            Button(p.name) {
                                draft.definition.entries.append(.init(presetID: p.id, duration: 60, transition: 1))
                                Haptics.selection()
                            }
                        }
                    } label: {
                        Label("Add preset", systemImage: "plus.circle.fill")
                    }
                    .disabled(presetChoices.isEmpty)
                } header: {
                    HStack {
                        Text("Order")
                        Spacer()
                        EditButton().font(.caption.weight(.semibold))
                    }
                } footer: {
                    if presetChoices.isEmpty { Text("Save a few presets first, then add them here.") }
                }
                Section("Playback") {
                    Toggle("Shuffle", isOn: $draft.definition.shuffle)
                    Stepper(value: $draft.definition.repeatCount, in: 0...127) {
                        HStack {
                            Text("Repeat")
                            Spacer()
                            Text(draft.definition.repeatCount == 0 ? "Forever" : "\(draft.definition.repeatCount)×")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Picker("When it ends", selection: $draft.definition.endPreset) {
                        Text("Keep last look").tag(0)
                        ForEach(presetChoices) { p in Text(p.name).tag(p.id) }
                    }
                }
                Section {
                    Stepper(value: $draft.id, in: 1...250) {
                        HStack {
                            Text("Saved as preset")
                            Spacer()
                            Text("#\(draft.id)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!draft.isNew)
                }
            }
            .navigationTitle(draft.isNew ? "New playlist" : "Edit playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let n = draft.name.trimmingCharacters(in: .whitespaces)
                        controller.savePlaylist(id: draft.id, name: n.isEmpty ? "Playlist \(draft.id)" : n,
                                                quickLabel: draft.quickLabel, definition: draft.definition)
                        dismiss()
                    }
                    .disabled(draft.definition.entries.isEmpty)
                }
            }
        }
    }
}
