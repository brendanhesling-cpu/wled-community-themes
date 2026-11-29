import SwiftUI

/// A saved look for one or more lights, kept in the app.
struct LightScene: Codable, Identifiable, Hashable {
    struct Entry: Codable, Hashable {
        var deviceID: UUID
        var patch: Data
    }
    var id = UUID()
    var name: String
    var emoji: String
    var entries: [Entry]
}

enum SceneStore {
    private static let key = "lumen.scenes.v1"
    static func load() -> [LightScene] {
        guard let d = AppGroup.defaults.data(forKey: key),
              let list = try? JSONDecoder().decode([LightScene].self, from: d) else { return [] }
        return list
    }
    static func save(_ list: [LightScene]) {
        if let d = try? JSONEncoder().encode(list) { AppGroup.defaults.set(d, forKey: key) }
    }
}

extension AppModel {
    func captureScene(name: String, emoji: String, deviceIDs: [UUID], replacing id: UUID? = nil) -> LightScene {
        var entries: [LightScene.Entry] = []
        for d in devices where deviceIDs.contains(d.id) {
            if let patch = controller(for: d).snapshotPatch(), let data = JSON.data(patch) {
                entries.append(.init(deviceID: d.id, patch: data))
            }
        }
        return LightScene(id: id ?? UUID(), name: name, emoji: emoji, entries: entries)
    }

    func activate(_ scene: LightScene) {
        Haptics.tap()
        for e in scene.entries {
            guard let d = devices.first(where: { $0.id == e.deviceID }), let patch = JSON.dict(e.patch) else { continue }
            controller(for: d).send(patch, refreshAfter: true)
        }
    }
}

struct ScenesRow: View {
    @EnvironmentObject private var model: AppModel
    @State private var scenes: [LightScene] = SceneStore.load()
    @State private var editing: LightScene?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Scenes").font(.title3.weight(.bold))
                Spacer()
                Button {
                    editing = LightScene(name: "", emoji: "✨", entries: [])
                } label: {
                    Image(systemName: "plus.circle.fill").font(.title3)
                }
                .accessibilityLabel("New scene")
            }
            if scenes.isEmpty {
                Text("Save how all your lights look right now, then bring it back with one tap.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(scenes) { s in
                            Button {
                                model.activate(s)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(s.emoji).font(.title2)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(s.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                        Text("\(s.entries.count) light\(s.entries.count == 1 ? "" : "s")")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                            .contextMenu {
                                Button {
                                    let updated = model.captureScene(name: s.name, emoji: s.emoji,
                                                                     deviceIDs: s.entries.map { $0.deviceID }, replacing: s.id)
                                    upsert(updated)
                                    Haptics.success()
                                } label: { Label("Update with current look", systemImage: "arrow.triangle.2.circlepath") }
                                Button { editing = s } label: { Label("Edit", systemImage: "pencil") }
                                Button(role: .destructive) {
                                    scenes.removeAll { $0.id == s.id }
                                    SceneStore.save(scenes)
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .sheet(item: $editing) { s in
            SceneEditorView(scene: s) { saved in upsert(saved) }
                .environmentObject(model)
        }
    }

    private func upsert(_ s: LightScene) {
        if let i = scenes.firstIndex(where: { $0.id == s.id }) { scenes[i] = s } else { scenes.append(s) }
        SceneStore.save(scenes)
    }
}

private struct SceneEditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var scene: LightScene
    var onSave: (LightScene) -> Void
    @State private var selected: Set<UUID> = []

    private let emojis = ["✨", "🌙", "☀️", "🎬", "🎉", "🕯️", "🌊", "🔥", "❤️", "🎮", "📚", "🛏️"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") { TextField("e.g. Movie time", text: $scene.name) }
                Section("Icon") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40))], spacing: 10) {
                        ForEach(emojis, id: \.self) { e in
                            Button { scene.emoji = e } label: {
                                Text(e).font(.title2).frame(width: 42, height: 42)
                                    .background(scene.emoji == e ? Color.primary.opacity(0.15) : .clear,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section {
                    ForEach(model.devices) { d in
                        Button {
                            if selected.contains(d.id) { selected.remove(d.id) } else { selected.insert(d.id) }
                        } label: {
                            HStack {
                                Label(d.name, systemImage: d.iconName).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: selected.contains(d.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected.contains(d.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            }
                        }
                    }
                } header: {
                    Text("Lights")
                } footer: {
                    Text("Saving captures exactly how these lights look right now.")
                }
            }
            .navigationTitle(scene.entries.isEmpty ? "New scene" : "Edit scene")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let name = scene.name.trimmingCharacters(in: .whitespaces)
                        let s = model.captureScene(name: name.isEmpty ? "Scene" : name, emoji: scene.emoji,
                                                   deviceIDs: Array(selected), replacing: scene.id)
                        onSave(s)
                        Haptics.success()
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
            .onAppear {
                selected = Set(scene.entries.map { $0.deviceID })
                if selected.isEmpty { selected = Set(model.devices.map { $0.id }) }
            }
        }
    }
}

/// Sends this light's look to other lights.
struct CopyLookView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<UUID> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.devices.filter { $0.id != controller.device.id }) { d in
                        Button {
                            if selected.contains(d.id) { selected.remove(d.id) } else { selected.insert(d.id) }
                        } label: {
                            HStack {
                                Label(d.name, systemImage: d.iconName).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: selected.contains(d.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected.contains(d.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            }
                        }
                    }
                } footer: {
                    Text("Copies the effect, palette, colors and brightness. Each light keeps its own segment layout.")
                }
            }
            .navigationTitle("Copy look to…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Copy") {
                        if let look = controller.lookPatch() {
                            for d in model.devices where selected.contains(d.id) {
                                model.controller(for: d).apply(look: look)
                            }
                            Haptics.success()
                        }
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
