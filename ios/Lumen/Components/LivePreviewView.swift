import SwiftUI

/// Shows what the LEDs are doing right now (via WLED's live view stream).
/// Falls back to a gradient of the segment colors when no stream is available.
struct LivePreviewView: View {
    @ObservedObject var controller: DeviceController
    @ObservedObject var live: LiveFeed
    var height: CGFloat = 34

    init(controller: DeviceController, height: CGFloat = 34) {
        self.controller = controller
        self.live = controller.live
        self.height = height
    }
    @AppStorage(SettingKey.showLivePreview) private var showLive = true

    var body: some View {
        Group {
            if showLive, let frame = live.frame, !frame.colors.isEmpty {
                if frame.is2D, let w = frame.width, let h = frame.height {
                    MatrixCanvas(colors: frame.colors, width: w, height: h)
                        .frame(height: max(height * 2.4, 90))
                } else {
                    StripCanvas(colors: frame.colors)
                        .frame(height: height)
                }
            } else {
                fallback.frame(height: height)
            }
        }
        .background {
            // Soft glow under the strip, like light spilling on a wall.
            fallback
                .blur(radius: 18)
                .opacity(controller.isOn ? 0.55 : 0)
                .padding(.horizontal, 12)
                .offset(y: 8)
        }
        .onAppear { if showLive { controller.beginLiveView() } }
        .onDisappear { if showLive { controller.endLiveView() } }
        .onChange(of: showLive) { _, live in
            if live { controller.beginLiveView() } else { controller.endLiveView() }
        }
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        let colors: [Color]
        if !controller.isOn {
            colors = [Color.primary.opacity(0.12), Color.primary.opacity(0.12)]
        } else if showLive, let frame = live.frame, !frame.colors.isEmpty {
            let step = max(1, frame.colors.count / 24)
            colors = stride(from: 0, to: frame.colors.count, by: step).map { frame.colors[$0].color }
        } else {
            var list: [Color] = []
            for seg in controller.segments where seg.isOn {
                let slot = seg.color(0)
                list.append(slot.color)
                let second = seg.color(1)
                if !second.isBlack { list.append(second.color) }
            }
            colors = list.isEmpty ? [controller.primaryColor.color, controller.primaryColor.color] : (list.count == 1 ? list + list : list)
        }
        return Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
    }
}

struct StripCanvas: View {
    var colors: [RGBW]

    var body: some View {
        Canvas { ctx, size in
            let n = colors.count
            guard n > 0 else { return }
            let w = size.width / CGFloat(n)
            for (i, c) in colors.enumerated() {
                let rect = CGRect(x: CGFloat(i) * w, y: 0, width: w + 0.6, height: size.height)
                ctx.fill(Path(rect), with: .color(boosted(c)))
            }
        }
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct MatrixCanvas: View {
    var colors: [RGBW]
    var width: Int
    var height: Int

    var body: some View {
        Canvas { ctx, size in
            guard width > 0, height > 0 else { return }
            let cell = min(size.width / CGFloat(width), size.height / CGFloat(height))
            let ox = (size.width - cell * CGFloat(width)) / 2
            let oy = (size.height - cell * CGFloat(height)) / 2
            for y in 0..<height {
                for x in 0..<width {
                    let i = y * width + x
                    guard i < colors.count else { continue }
                    let r = CGRect(x: ox + CGFloat(x) * cell + 0.5, y: oy + CGFloat(y) * cell + 0.5,
                                   width: cell - 1, height: cell - 1)
                    ctx.fill(Path(roundedRect: r, cornerRadius: cell * 0.25), with: .color(boosted(colors[i])))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Dim LEDs look black on screen; lift them slightly so the preview reads well.
private func boosted(_ c: RGBW) -> Color {
    let m = max(c.r, c.g, c.b, c.w)
    guard m > 0 else { return Color(white: 0.08) }
    let k = min(3.0, 255.0 / Double(m)) * 0.35 + 0.65
    return Color(red: min(1, Double(c.r) / 255 * k),
                 green: min(1, Double(c.g) / 255 * k),
                 blue: min(1, Double(c.b) / 255 * k))
}
