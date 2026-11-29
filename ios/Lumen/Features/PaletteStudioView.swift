import PhotosUI
import SwiftUI
import UIKit

struct PaletteStop: Identifiable, Equatable {
    var id = UUID()
    var position: Double
    var color: RGBW
}

enum ColorExtractor {
    /// Finds the main colors of an image with a small k-means.
    static func dominantColors(in image: UIImage, count k: Int = 5) -> [RGBW] {
        let side = 48
        guard let cg = image.cgImage else { return [] }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var points: [(Double, Double, Double)] = []
        for i in stride(from: 0, to: pixels.count, by: 4) {
            points.append((Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])))
        }
        guard !points.isEmpty else { return [] }
        var centers = (0..<k).map { points[($0 * points.count) / k] }
        var counts = [Int](repeating: 0, count: k)
        for _ in 0..<10 {
            var sums = [(Double, Double, Double)](repeating: (0, 0, 0), count: k)
            counts = [Int](repeating: 0, count: k)
            for p in points {
                var best = 0
                var bestD = Double.greatestFiniteMagnitude
                for (ci, c) in centers.enumerated() {
                    let d = (p.0 - c.0) * (p.0 - c.0) + (p.1 - c.1) * (p.1 - c.1) + (p.2 - c.2) * (p.2 - c.2)
                    if d < bestD { bestD = d; best = ci }
                }
                sums[best].0 += p.0; sums[best].1 += p.1; sums[best].2 += p.2
                counts[best] += 1
            }
            for ci in 0..<k where counts[ci] > 0 {
                let n = Double(counts[ci])
                centers[ci] = (sums[ci].0 / n, sums[ci].1 / n, sums[ci].2 / n)
            }
        }
        let colors = centers.enumerated()
            .filter { counts[$0.offset] > 0 }
            .map { RGBW(r: Int($0.element.0), g: Int($0.element.1), b: Int($0.element.2)) }
        // LEDs look best with saturated colors: boost them and order by hue.
        return colors.map { c -> RGBW in
            var hsv = c.hsv
            hsv.s = min(1, hsv.s * 1.4)
            hsv.v = max(0.4, hsv.v)
            return RGBW(hsv: hsv)
        }
        .sorted { $0.hsv.h < $1.hsv.h }
    }
}

struct PaletteStudioView: View {
    @ObservedObject var controller: DeviceController
    @Environment(\.dismiss) private var dismiss
    @State private var stops: [PaletteStop] = [
        PaletteStop(position: 0, color: RGBW(r: 255, g: 0, b: 120)),
        PaletteStop(position: 0.5, color: RGBW(r: 120, g: 0, b: 255)),
        PaletteStop(position: 1, color: RGBW(r: 0, g: 200, b: 255))
    ]
    @State private var photo: PhotosPickerItem?
    @State private var slot = 0
    @State private var saving = false

    private var gradient: Gradient {
        Gradient(stops: stops.sorted { $0.position < $1.position }.map { Gradient.Stop(color: $0.color.color, location: $0.position) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    GradientBar(gradient: gradient, height: 44)
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Make a palette from a photo", systemImage: "photo.on.rectangle.angled")
                    }
                }
                Section("Colors") {
                    ForEach($stops) { $stop in
                        HStack {
                            ColorPicker("", selection: Binding(get: { stop.color.color }, set: { c in
                                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                                UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
                                stop.color = RGBW(r: Int(r * 255), g: Int(g * 255), b: Int(b * 255))
                            }), supportsOpacity: false)
                            .labelsHidden()
                            Slider(value: $stop.position, in: 0...1)
                            Text("\(Int(stop.position * 100))%").monospacedDigit().frame(width: 44)
                        }
                    }
                    .onDelete { if stops.count - $0.count >= 2 { stops.remove(atOffsets: $0) } }
                    Button {
                        stops.append(PaletteStop(position: 1, color: .random()))
                    } label: {
                        Label("Add color", systemImage: "plus.circle.fill")
                    }
                    .disabled(stops.count >= 16)
                    Button {
                        let n = stops.count
                        for i in stops.indices { stops[i].position = n > 1 ? Double(i) / Double(n - 1) : 0 }
                    } label: {
                        Label("Space evenly", systemImage: "arrow.left.and.right")
                    }
                }
                Section {
                    Button {
                        let sorted = stops.sorted { $0.position < $1.position }.map { $0.color }
                        controller.setColors(Array(sorted.prefix(3)))
                        Haptics.success()
                    } label: {
                        Label("Use first 3 as the light's colors", systemImage: "paintpalette")
                    }
                }
                Section {
                    Picker("Save in slot", selection: $slot) {
                        ForEach(0..<10, id: \.self) { Text("Custom \($0 + 1)").tag($0) }
                    }
                    Button {
                        save()
                    } label: {
                        HStack {
                            if saving { ProgressView() }
                            Label("Save to light as a palette", systemImage: "square.and.arrow.down.on.square")
                        }
                    }
                    .disabled(saving)
                } footer: {
                    Text("Custom palettes appear at the end of the palette list on the light (needs WLED 0.14 or newer). Saving into a used slot replaces it.")
                }
            }
            .navigationTitle("Palette studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else { return }
                    let colors = ColorExtractor.dominantColors(in: image, count: 5)
                    guard !colors.isEmpty else { return }
                    let n = colors.count
                    stops = colors.enumerated().map { PaletteStop(position: n > 1 ? Double($0.offset) / Double(n - 1) : 0, color: $0.element) }
                    Haptics.success()
                }
            }
            .toast($controller.toast)
        }
    }

    private func save() {
        saving = true
        let list = stops.map { (position: Int(($0.position * 255).rounded()), color: $0.color) }
        Task {
            let ok = await controller.uploadPalette(slot: slot, stops: list)
            saving = false
            if ok {
                controller.toast = "Saved as Custom \(slot + 1)."
                Haptics.success()
                if let p = controller.palettes.first(where: { $0.id == 255 - slot }) { controller.setPalette(p.id) }
            }
        }
    }
}
