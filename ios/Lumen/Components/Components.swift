import SwiftUI
import SafariServices
import UIKit

// MARK: - Card

/// The rounded "glass" container used across the app.
struct Card<Content: View>: View {
    var padding: CGFloat
    var content: Content

    init(padding: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(.regularMaterial)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            }
    }
}

struct CardHeader<Trailing: View>: View {
    var title: String
    var systemImage: String
    var trailing: Trailing

    init(_ title: String, systemImage: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.systemImage = systemImage
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
            Text(title)
                .font(.headline)
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(_ title: String, systemImage: String) {
        self.init(title, systemImage: systemImage) { EmptyView() }
    }
}

// MARK: - Pill slider

/// A big, finger-friendly slider in the style of Control Center.
/// Drags are relative, so touching it never makes the value jump.
struct PillSlider: View {
    var title: String
    var systemImage: String?
    var value: Double
    var range: ClosedRange<Double> = 0...255
    var step: Double = 1
    var tint: Color? = nil
    var height: CGFloat = 44
    var trackGradient: Gradient?
    var format: (Double) -> String = { "\(Int($0.rounded()))" }
    var onChange: (Double, Bool) -> Void

    @State private var local: Double?
    @State private var startValue: Double = 0
    @State private var dragging = false
    @State private var lastHapticEdge: Int = 0

    private var shown: Double { local ?? value }
    private var span: Double { max(0.0001, range.upperBound - range.lowerBound) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !title.isEmpty {
                HStack {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(format(shown))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                }
            }
            GeometryReader { geo in
                let frac = CGFloat((shown - range.lowerBound) / span)
                ZStack(alignment: .leading) {
                    if let trackGradient {
                        Capsule().fill(LinearGradient(gradient: trackGradient, startPoint: .leading, endPoint: .trailing))
                        Capsule()
                            .strokeBorder(.white.opacity(0.9), lineWidth: 3)
                            .frame(width: height, height: height)
                            .shadow(color: .black.opacity(0.35), radius: 4)
                            .offset(x: (geo.size.width - height) * frac)
                    } else {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(tint.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(.tint))
                            .frame(width: max(height, height + (geo.size.width - height) * frac))
                        if let systemImage {
                            Image(systemName: systemImage)
                                .font(.system(size: height * 0.38, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: height, height: height)
                        }
                    }
                }
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            if !dragging {
                                dragging = true
                                startValue = shown
                            }
                            let usable = max(1, geo.size.width - height)
                            let delta = Double(g.translation.width / usable) * span
                            var nv = min(max(startValue + delta, range.lowerBound), range.upperBound)
                            nv = (nv / step).rounded() * step
                            if nv != local {
                                local = nv
                                onChange(nv, false)
                                let edge = nv <= range.lowerBound ? -1 : (nv >= range.upperBound ? 1 : 0)
                                if edge != 0 && edge != lastHapticEdge { Haptics.soft() }
                                lastHapticEdge = edge
                            }
                        }
                        .onEnded { _ in
                            dragging = false
                            onChange(local ?? value, true)
                        }
                )
            }
            .frame(height: height)
            .clipShape(Capsule())
            .scaleEffect(y: dragging ? 1.06 : 1, anchor: .center)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: dragging)
        }
        .onChange(of: value) { _, _ in
            if !dragging { local = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(format(shown))
        .accessibilityAdjustableAction { direction in
            let delta = span / 20
            let nv: Double
            switch direction {
            case .increment: nv = min(range.upperBound, shown + delta)
            case .decrement: nv = max(range.lowerBound, shown - delta)
            @unknown default: nv = shown
            }
            local = nv
            onChange(nv, true)
        }
    }
}

// MARK: - Chips & small pieces

struct Chip: View {
    var title: String
    var systemImage: String?
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 5) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.08)), in: Capsule())
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        }
        .buttonStyle(.plain)
    }
}

struct ToggleTile: View {
    var title: String
    var systemImage: String
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isOn ? Color.white : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.07)),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct GradientBar: View {
    var gradient: Gradient
    var height: CGFloat = 10

    var body: some View {
        Capsule()
            .fill(LinearGradient(gradient: gradient, startPoint: .leading, endPoint: .trailing))
            .frame(height: height)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct ColorDot: View {
    var color: RGBW
    var size: CGFloat = 30
    var selected: Bool = false

    var body: some View {
        Circle()
            .fill(color.color)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
            .overlay(
                Circle()
                    .strokeBorder(Color.primary, lineWidth: selected ? 2.5 : 0)
                    .padding(-4)
            )
            .shadow(color: color.color.opacity(color.isBlack ? 0 : 0.45), radius: selected ? 6 : 2)
    }
}

struct StatusDot: View {
    var connection: DeviceController.Connection

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .overlay(Circle().stroke(color.opacity(0.4), lineWidth: 3).scaleEffect(1.6))
    }

    private var color: Color {
        switch connection {
        case .online: return .green
        case .connecting: return .yellow
        case .offline: return .red
        }
    }
}

struct EmptyStateView: View {
    var title: String
    var message: String
    var systemImage: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.tint)
                .symbolEffect(.pulse, options: .repeating)
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

struct InfoRow: View {
    var title: String
    var value: String
    var systemImage: String?

    var body: some View {
        HStack {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(.tint)
                    .frame(width: 24)
            }
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

// MARK: - Toast

struct ToastModifier: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let message {
                Text(message)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.thinMaterial, in: Capsule())
                    .shadow(radius: 8)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(nanoseconds: 2_400_000_000)
                        withAnimation { self.message = nil }
                    }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: message)
    }
}

extension View {
    func toast(_ message: Binding<String?>) -> some View {
        modifier(ToastModifier(message: message))
    }
}

// MARK: - Safari

struct SafariView: UIViewControllerRepresentable {
    var url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let vc = SFSafariViewController(url: url)
        vc.dismissButtonStyle = .done
        return vc
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct IdentifiedURL: Identifiable {
    var url: URL
    var id: String { url.absoluteString }
}

// MARK: - Share sheet

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
