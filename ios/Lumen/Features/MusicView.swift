import SwiftUI

struct MusicView: View {
    @ObservedObject var controller: DeviceController
    @ObservedObject private var engine = MusicEngine.shared
    @Environment(\.dismiss) private var dismiss

    private var audioEffects: [EffectItem] {
        controller.effects.filter { $0.meta.isAudioReactive }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Card {
                        VStack(spacing: 14) {
                            Visualizer(bands: engine.bands, beat: engine.beat, active: engine.isRunning)
                                .frame(height: 120)
                            HStack {
                                Label(engine.isRunning ? "Listening" : "Not listening",
                                      systemImage: engine.isRunning ? "mic.fill" : "mic.slash")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(engine.isRunning ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                                Spacer()
                                if let name = engine.targetName, engine.isRunning {
                                    Text("→ \(name)").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    VStack(spacing: 10) {
                        ForEach(MusicEngine.Mode.allCases) { m in
                            Button {
                                guard !engine.isRunning else { return }
                                engine.mode = m
                                Haptics.selection()
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    Image(systemName: m == .audioSync ? "waveform.badge.mic" : "metronome.fill")
                                        .font(.title2)
                                        .foregroundStyle(.tint)
                                        .frame(width: 34)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(m.title).font(.headline).foregroundStyle(.primary)
                                        Text(m.detail).font(.footnote).foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: engine.mode == m ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(engine.mode == m ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                                }
                                .padding(14)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .opacity(engine.isRunning && engine.mode != m ? 0.5 : 1)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Card {
                        VStack(alignment: .leading, spacing: 14) {
                            PillSlider(title: "Sensitivity", systemImage: "ear.fill", value: engine.sensitivity * 100,
                                       range: 25...300, step: 5, height: 40, format: { "\(Int($0))%" }) { v, _ in
                                engine.sensitivity = v / 100
                            }
                            if engine.mode == .pulse {
                                PillSlider(title: "Lowest brightness", systemImage: "sun.min", value: engine.minBrightness,
                                           range: 0...80, height: 40, format: { "\(Int($0))%" }) { v, _ in
                                    engine.minBrightness = v
                                }
                                Toggle("Change color on each beat", isOn: $engine.colorOnBeat)
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                    }

                    if engine.mode == .audioSync {
                        Card {
                            VStack(alignment: .leading, spacing: 12) {
                                CardHeader("Get the light ready", systemImage: "checklist")
                                Text("1. Tap below once so the light listens for your phone.")
                                Text("2. Pick a sound-reactive effect.")
                                Text("3. Press Start and play some music.")
                                Button {
                                    engine.prepareLight(controller)
                                } label: {
                                    Label("Make this light listen to my phone", systemImage: "antenna.radiowaves.left.and.right")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .disabled(controller.device.isDemo)
                                if !audioEffects.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(audioEffects) { e in
                                                Chip(title: e.name, systemImage: "waveform", isOn: controller.mainSegment?.fx == e.id) {
                                                    controller.setEffect(e.id)
                                                }
                                            }
                                        }
                                        .padding(.vertical, 2)
                                    }
                                } else {
                                    Text("This light didn't list any sound-reactive effects. Try Pulse mode instead.")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .font(.subheadline)
                        }
                    }

                    if let err = engine.errorText {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }

                    Button {
                        if engine.isRunning {
                            engine.stop()
                        } else {
                            Task { await engine.start(controller: controller) }
                        }
                    } label: {
                        Label(engine.isRunning ? "Stop" : "Start listening",
                              systemImage: engine.isRunning ? "stop.fill" : "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(engine.isRunning ? .red : nil)

                    Text("Keep Lumen open while listening. Music playing on this phone keeps playing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(16)
            }
            .background { AmbientBackground(controller: controller) }
            .navigationTitle("Music mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .toast($controller.toast)
        }
    }
}

private struct Visualizer: View {
    var bands: [Float]
    var beat: Bool
    var active: Bool

    var body: some View {
        GeometryReader { geo in
            let n = max(1, bands.count)
            let spacing: CGFloat = 5
            let w = (geo.size.width - spacing * CGFloat(n - 1)) / CGFloat(n)
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(0..<n, id: \.self) { i in
                    let v = CGFloat(i < bands.count ? bands[i] : 0)
                    Capsule()
                        .fill(LinearGradient(colors: [Color(hue: Double(i) / Double(n) * 0.8, saturation: 0.9, brightness: 1),
                                                      Color(hue: Double(i) / Double(n) * 0.8, saturation: 0.6, brightness: 1)],
                                             startPoint: .bottom, endPoint: .top))
                        .frame(width: w, height: max(6, geo.size.height * (active ? v : 0.05)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .scaleEffect(beat ? 1.03 : 1, anchor: .bottom)
            .animation(.easeOut(duration: 0.08), value: bands)
        }
        .accessibilityLabel("Sound levels")
    }
}
