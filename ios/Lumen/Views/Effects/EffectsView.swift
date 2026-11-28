import SwiftUI

struct EffectsView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case effects = "Effects", palettes = "Palettes"
        var id: String { rawValue }
    }

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", favorites = "Favorites", oneD = "1D", twoD = "2D", audio = "Audio", palette = "Uses palette"
        var id: String { rawValue }
        var systemImage: String {
            switch self {
            case .all: return "square.grid.2x2"
            case .favorites: return "star.fill"
            case .oneD: return "line.3.horizontal"
            case .twoD: return "square.grid.3x3.fill"
            case .audio: return "waveform"
            case .palette: return "paintpalette"
            }
        }
    }

    enum Sort: String, CaseIterable, Identifiable {
        case name = "Name", number = "Number"
        var id: String { rawValue }
    }

    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    @State private var mode: Mode = .effects
    @State private var filter: Filter = .all
    @State private var sort: Sort = .name
    @State private var query = ""
    @State private var showTuning = false
    @AppStorage(SettingKey.effectLayout) private var layout = 0
    @AppStorage(SettingKey.showEffectFlags) private var showFlags = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Show", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if mode == .effects {
                    nowPlaying
                    filterBar
                    effectsGrid
                } else {
                    PaletteListView(controller: controller, compact: false, externalQuery: query)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background { AmbientBackground(controller: controller) }
        .navigationTitle(mode.rawValue)
        .searchable(text: $query, prompt: mode == .effects ? "Search effects" : "Search palettes")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                DeviceSwitcher(controller: controller)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Layout", selection: $layout) {
                        Label("Grid", systemImage: "square.grid.2x2").tag(0)
                        Label("List", systemImage: "list.bullet").tag(1)
                    }
                    Picker("Sort by", selection: $sort) {
                        ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("Show badges", isOn: $showFlags)
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("View options")
            }
        }
        .sheet(isPresented: $showTuning) {
            NavigationStack {
                ScrollView {
                    EffectControls(controller: controller, showPalettes: .constant(false))
                        .padding()
                }
                .navigationTitle("Tune effect")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showTuning = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }

    private var nowPlaying: some View {
        Card(padding: 14) {
            HStack(spacing: 12) {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: controller.isOn)
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Now playing").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(controller.currentEffect?.name ?? "Solid").font(.headline).lineLimit(1)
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
                Button("Tune") { showTuning = true }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases) { f in
                    Chip(title: f.rawValue, systemImage: f.systemImage, isOn: filter == f) { filter = f }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var filtered: [EffectItem] {
        var list = controller.effects
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { list = list.filter { $0.name.localizedCaseInsensitiveContains(q) } }
        switch filter {
        case .all: break
        case .favorites: list = list.filter { model.favoriteEffects.contains($0.name) }
        case .oneD: list = list.filter { $0.meta.is1D }
        case .twoD: list = list.filter { $0.meta.is2D }
        case .audio: list = list.filter { $0.meta.isAudioReactive }
        case .palette: list = list.filter { $0.meta.usesPalette }
        }
        switch sort {
        case .name:
            list.sort { a, b in
                if a.id == 0 { return true }
                if b.id == 0 { return false }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        case .number:
            list.sort { $0.id < $1.id }
        }
        return list
    }

    @ViewBuilder
    private var effectsGrid: some View {
        let items = filtered
        if items.isEmpty {
            EmptyStateView(title: controller.effects.isEmpty ? "Loading effects…" : "No matches",
                           message: filter == .favorites ? "Touch and hold an effect to add it to your favorites." : "Try a different search or filter.",
                           systemImage: filter == .favorites ? "star" : "magnifyingglass")
        } else if layout == 0 {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(items) { e in
                    EffectTile(effect: e, isCurrent: e.id == controller.mainSegment?.fx,
                               isFavorite: model.favoriteEffects.contains(e.name), showFlags: showFlags,
                               gradient: tileGradient(e)) {
                        controller.setEffect(e.id)
                    }
                    .contextMenu { contextMenu(for: e) }
                }
            }
        } else {
            LazyVStack(spacing: 8) {
                ForEach(items) { e in
                    EffectRow(effect: e, isCurrent: e.id == controller.mainSegment?.fx,
                              isFavorite: model.favoriteEffects.contains(e.name), showFlags: showFlags) {
                        controller.setEffect(e.id)
                    }
                    .contextMenu { contextMenu(for: e) }
                }
            }
        }
    }

    @ViewBuilder
    private func contextMenu(for e: EffectItem) -> some View {
        Button {
            model.toggleFavorite(effect: e.name)
        } label: {
            if model.favoriteEffects.contains(e.name) {
                Label("Remove from favorites", systemImage: "star.slash")
            } else {
                Label("Add to favorites", systemImage: "star")
            }
        }
        Button {
            controller.setEffect(e.id)
            showTuning = true
        } label: {
            Label("Play and tune", systemImage: "slider.horizontal.3")
        }
        Text("Effect #\(e.id)")
    }

    private func tileGradient(_ e: EffectItem) -> Gradient {
        let slots = controller.mainSegment?.colors ?? []
        if e.meta.usesPalette, let g = controller.currentPalette?.gradient {
            return g.gradient(slots: slots)
        }
        let used = slots.enumerated().filter { i, c in i < e.meta.colorSlots.count && e.meta.colorSlots[i] != nil && !c.isBlack }.map { $0.element.color }
        if used.count >= 2 { return Gradient(colors: used) }
        if let one = used.first { return Gradient(colors: [one, one.opacity(0.4)]) }
        return Gradient(colors: [.gray.opacity(0.4), .gray.opacity(0.2)])
    }
}

private struct EffectTile: View {
    var effect: EffectItem
    var isCurrent: Bool
    var isFavorite: Bool
    var showFlags: Bool
    var gradient: Gradient
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(gradient: gradient, startPoint: .leading, endPoint: .trailing))
                        .frame(height: 54)
                        .overlay {
                            if isCurrent {
                                Image(systemName: "waveform")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(.white)
                                    .shadow(radius: 3)
                                    .symbolEffect(.variableColor.iterative, options: .repeating)
                            }
                        }
                    if isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .padding(6)
                            .shadow(radius: 2)
                    }
                }
                Text(effect.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if showFlags {
                    FlagRow(meta: effect.meta)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.06)),
                                  lineWidth: isCurrent ? 2.5 : 1)
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(effect.name)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private struct EffectRow: View {
    var effect: EffectItem
    var isCurrent: Bool
    var isFavorite: Bool
    var showFlags: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text("\(effect.id)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 30, alignment: .trailing)
                Text(effect.name)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(.primary)
                if isFavorite {
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                }
                Spacer()
                if showFlags { FlagRow(meta: effect.meta) }
                if isCurrent {
                    Image(systemName: "checkmark").foregroundStyle(.tint).font(.body.weight(.bold))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }
}

private struct FlagRow: View {
    var meta: EffectMeta

    var body: some View {
        HStack(spacing: 4) {
            if meta.is2D { flag("square.grid.3x3.fill") }
            if meta.volumeReactive { flag("waveform") }
            if meta.frequencyReactive { flag("chart.bar.fill") }
            if meta.usesPalette { flag("paintpalette.fill") }
            if !meta.sliders.isEmpty { flag("slider.horizontal.3") }
        }
        .foregroundStyle(.secondary)
    }

    private func flag(_ name: String) -> some View {
        Image(systemName: name).font(.caption2)
    }
}

// MARK: - Palettes

struct PaletteListView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", favorites = "Favorites", colors = "From colors", custom = "Custom"
        var id: String { rawValue }
    }

    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    var compact: Bool
    var externalQuery: String = ""
    @State private var filter: Filter = .all
    @State private var localQuery = ""

    var body: some View {
        Group {
            if compact {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("Search palettes", text: $localQuery)
                            .textFieldStyle(.roundedBorder)
                        content
                    }
                    .padding()
                }
            } else {
                content
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Filter.allCases) { f in
                        Chip(title: f.rawValue, systemImage: nil, isOn: filter == f) { filter = f }
                    }
                    Spacer(minLength: 8)
                    Button {
                        controller.randomPalette()
                    } label: {
                        Label("Random", systemImage: "shuffle")
                            .font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.vertical, 2)
            }
            if !(controller.currentMeta.usesPalette) {
                Label("The current effect doesn't use a palette, so changes here won't show until you pick one that does.",
                      systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            LazyVStack(spacing: 8) {
                ForEach(items) { p in
                    PaletteRow(palette: p, slots: controller.mainSegment?.colors ?? [],
                               isCurrent: p.id == controller.mainSegment?.pal,
                               isFavorite: model.favoritePalettes.contains(p.name)) {
                        controller.setPalette(p.id)
                    }
                    .contextMenu {
                        Button {
                            model.toggleFavorite(palette: p.name)
                        } label: {
                            if model.favoritePalettes.contains(p.name) {
                                Label("Remove from favorites", systemImage: "star.slash")
                            } else {
                                Label("Add to favorites", systemImage: "star")
                            }
                        }
                        Text("Palette #\(p.id)")
                    }
                }
            }
        }
    }

    private var items: [PaletteItem] {
        var list = controller.palettes
        let q = (compact ? localQuery : externalQuery).trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { list = list.filter { $0.name.localizedCaseInsensitiveContains(q) } }
        switch filter {
        case .all: break
        case .favorites: list = list.filter { model.favoritePalettes.contains($0.name) }
        case .colors: list = list.filter { $0.name.hasPrefix("*") || $0.id == 0 }
        case .custom: list = list.filter { $0.isCustom }
        }
        return list
    }
}

private struct PaletteRow: View {
    var palette: PaletteItem
    var slots: [RGBW]
    var isCurrent: Bool
    var isFavorite: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(palette.name.replacingOccurrences(of: "* ", with: ""))
                        .font(.subheadline.weight(isCurrent ? .bold : .semibold))
                        .foregroundStyle(.primary)
                    if palette.name.hasPrefix("*") {
                        Badge(text: "Uses colors", systemImage: "paintpalette")
                    }
                    if isFavorite {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                    }
                    Spacer()
                    if isCurrent {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                    }
                }
                GradientBar(gradient: palette.gradient?.gradient(slots: slots)
                            ?? Gradient(colors: [.gray.opacity(0.4), .gray.opacity(0.15)]), height: 16)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.clear), lineWidth: 2)
            }
        }
        .buttonStyle(PressableStyle())
    }
}
