import SwiftUI
import UIKit

/// A hue/saturation wheel. Brightness of the color is controlled separately.
struct ColorWheel: View {
    var hue: Double
    var saturation: Double
    var onChange: (Double, Double, Bool) -> Void

    @State private var dragging = false
    @State private var localHue: Double?
    @State private var localSat: Double?

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = size / 2
            let h = localHue ?? hue
            let s = localSat ?? saturation
            let angle = h * 2 * .pi
            let knob = CGPoint(x: radius + CGFloat(cos(angle) * s) * radius,
                               y: radius + CGFloat(sin(angle) * s) * radius)

            ZStack {
                Circle()
                    .fill(AngularGradient(
                        gradient: Gradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map {
                            Color(hue: $0, saturation: 1, brightness: 1)
                        }),
                        center: .center))
                Circle()
                    .fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center,
                                         startRadius: 0, endRadius: radius))
                Circle()
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)

                Circle()
                    .fill(Color(hue: h, saturation: s, brightness: 1))
                    .frame(width: dragging ? 44 : 34, height: dragging ? 44 : 34)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 4))
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                    .position(knob)
                    .animation(.spring(response: 0.25, dampingFraction: 0.7), value: dragging)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        dragging = true
                        let (nh, ns) = Self.hueSat(at: g.location, radius: radius)
                        if Int(nh * 36) != Int((localHue ?? hue) * 36) { Haptics.selection() }
                        localHue = nh
                        localSat = ns
                        onChange(nh, ns, false)
                    }
                    .onEnded { g in
                        dragging = false
                        let (nh, ns) = Self.hueSat(at: g.location, radius: radius)
                        onChange(nh, ns, true)
                    }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: hue) { _, _ in if !dragging { localHue = nil } }
        .onChange(of: saturation) { _, _ in if !dragging { localSat = nil } }
        .accessibilityLabel("Color wheel")
        .accessibilityValue("Hue \(Int(hue * 360)) degrees, saturation \(Int(saturation * 100)) percent")
    }

    private static func hueSat(at p: CGPoint, radius: CGFloat) -> (Double, Double) {
        let dx = p.x - radius, dy = p.y - radius
        var a = atan2(dy, dx) / (2 * .pi)
        if a < 0 { a += 1 }
        let dist = min(1, sqrt(dx * dx + dy * dy) / max(1, radius))
        return (Double(a), Double(dist))
    }
}

/// A row of tappable color swatches.
struct SwatchRow: View {
    var colors: [RGBW]
    var selected: RGBW?
    var size: CGFloat = 30
    var onPick: (RGBW) -> Void
    var onLongPress: ((RGBW) -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                    Button {
                        Haptics.selection()
                        onPick(c)
                    } label: {
                        ColorDot(color: c, size: size, selected: selected == c)
                    }
                    .buttonStyle(PressableStyle())
                    .contextMenu {
                        if let onLongPress {
                            Button {
                                onLongPress(c)
                            } label: {
                                Label("Remove from favorites", systemImage: "star.slash")
                            }
                        }
                        Button {
                            UIPasteboard.general.string = "#" + c.hex
                        } label: {
                            Label("Copy #\(c.hex)", systemImage: "doc.on.doc")
                        }
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
        }
    }
}
