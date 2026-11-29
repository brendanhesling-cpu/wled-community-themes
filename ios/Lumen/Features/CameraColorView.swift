import AVFoundation
import SwiftUI
import UIKit

/// Samples the color in the middle of the camera view.
final class CameraSampler: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var color: RGBW = .white
    @Published var denied = false
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "lumen.camera")
    private var configured = false

    func start() {
        Task {
            let ok = await AVCaptureDevice.requestAccess(for: .video)
            await MainActor.run { self.denied = !ok }
            guard ok else { return }
            queue.async { [weak self] in
                guard let self else { return }
                if !self.configured { self.configure() }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func stop() {
        queue.async { [weak self] in self?.session.stopRunning() }
    }

    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = .medium
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
            session.addInput(input)
        }
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        configured = true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        let p = base.assumingMemoryBound(to: UInt8.self)
        let box = max(4, min(w, h) / 12)
        var r = 0, g = 0, b = 0, n = 0
        var y = h / 2 - box
        while y < h / 2 + box {
            var x = w / 2 - box
            while x < w / 2 + box {
                let o = y * bpr + x * 4
                b += Int(p[o]); g += Int(p[o + 1]); r += Int(p[o + 2]); n += 1
                x += 2
            }
            y += 2
        }
        guard n > 0 else { return }
        let c = RGBW(r: r / n, g: g / n, b: b / n)
        DispatchQueue.main.async { self.color = c }
    }
}

private final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ uiView: PreviewUIView, context: Context) {}
}

struct CameraColorView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: DeviceController
    @StateObject private var sampler = CameraSampler()
    @Environment(\.dismiss) private var dismiss
    @State private var follow = false
    @State private var boost = true
    @State private var lastSent = Date.distantPast

    private var shown: RGBW {
        guard boost else { return sampler.color }
        var hsv = sampler.color.hsv
        hsv.s = min(1, hsv.s * 1.6)
        hsv.v = max(0.35, min(1, hsv.v * 1.4))
        return RGBW(hsv: hsv)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CameraPreview(session: sampler.session).ignoresSafeArea()
                Circle()
                    .strokeBorder(.white, lineWidth: 3)
                    .frame(width: 70, height: 70)
                    .shadow(radius: 4)
                VStack {
                    Spacer()
                    VStack(spacing: 14) {
                        HStack(spacing: 14) {
                            Circle().fill(shown.color).frame(width: 54, height: 54)
                                .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 2))
                            VStack(alignment: .leading) {
                                Text("#\(shown.hex)").font(.headline.monospaced())
                                Text(follow ? "Lights are following the camera" : "Aim the circle at a color")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        Toggle("Make colors more vivid", isOn: $boost)
                        Toggle("Follow live", isOn: $follow)
                        Button {
                            controller.setColor(shown, slot: controller.selectedColorSlot, final: true)
                            model.rememberColor(shown)
                            Haptics.success()
                        } label: {
                            Label("Use this color", systemImage: "eyedropper.full").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .padding()
                }
                if sampler.denied {
                    EmptyStateView(title: "Camera is off",
                                   message: "Allow camera access for Lumen in Settings → Privacy & Security → Camera.",
                                   systemImage: "camera.fill")
                        .background(.regularMaterial)
                }
            }
            .navigationTitle("Camera color")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear { sampler.start() }
            .onDisappear { sampler.stop() }
            .onChange(of: sampler.color) { _, _ in
                guard follow, Date().timeIntervalSince(lastSent) > 0.15 else { return }
                lastSent = Date()
                let col = shown.array(includeWhite: controller.hasWhite)
                controller.sendRealtime(["seg": controller.targetIDs.map { ["id": $0, "col": [col]] as [String: Any] }, "tt": 1])
            }
        }
    }
}
