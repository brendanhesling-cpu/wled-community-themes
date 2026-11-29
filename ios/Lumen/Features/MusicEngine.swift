import Accelerate
import AVFoundation
import Foundation
import Network
import UIKit

/// Listens through the iPhone microphone and drives a light with it.
///
/// Two modes:
/// - **WLED audio effects**: sends WLED's own "Audio Sync" packets so the
///   light's sound-reactive effects react to your phone's microphone.
/// - **Pulse**: works on any light; brightness (and optionally color) follows the beat.
@MainActor
final class MusicEngine: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case audioSync, pulse
        var id: String { rawValue }
        var title: String {
            switch self {
            case .audioSync: return "WLED audio effects"
            case .pulse: return "Pulse to the beat"
            }
        }
        var detail: String {
            switch self {
            case .audioSync:
                return "Feeds your phone's microphone into the light's own sound-reactive effects (needs WLED's AudioReactive feature, standard on ESP32 builds)."
            case .pulse:
                return "Works with any WLED light: brightness jumps with the music, and colors can shift on each beat."
            }
        }
    }

    static let shared = MusicEngine()

    @Published private(set) var isRunning = false
    @Published private(set) var level: Float = 0
    @Published private(set) var bands: [Float] = Array(repeating: 0, count: 16)
    @Published private(set) var beat = false
    @Published private(set) var errorText: String?
    @Published var mode: Mode = .audioSync
    @Published var sensitivity: Double = 1.0
    @Published var colorOnBeat = true
    @Published var minBrightness: Double = 20
    @Published private(set) var targetName: String?

    private var processor: AudioProcessor?
    private weak var controller: DeviceController?
    private var savedBrightness: Int?
    private var lastPulseSend = Date.distantPast
    private var hue: Double = 0

    func start(controller: DeviceController) async {
        guard !isRunning else { return }
        errorText = nil
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else {
            errorText = "Lumen needs microphone access. Turn it on in Settings → Privacy & Security → Microphone."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            errorText = "Couldn't start the microphone: \(error.localizedDescription)"
            return
        }

        self.controller = controller
        targetName = controller.device.name
        savedBrightness = controller.brightness

        var udpHost: String?
        if mode == .audioSync && !controller.device.isDemo {
            udpHost = HTTPTransport.normalize(controller.device.host)?.host
        }
        let p = AudioProcessor(udpHost: udpHost)
        p.onFrame = { [weak self] frame in
            self?.handle(frame)
        }
        do {
            try p.start()
        } catch {
            errorText = "Couldn't listen to the microphone: \(error.localizedDescription)"
            return
        }
        processor = p
        isRunning = true
        UIApplication.shared.isIdleTimerDisabled = true
        Haptics.success()
    }

    func stop() {
        guard isRunning else { return }
        processor?.stop()
        processor = nil
        isRunning = false
        level = 0
        bands = Array(repeating: 0, count: 16)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if mode == .pulse, let c = controller, let b = savedBrightness {
            c.send(["bri": max(1, b), "tt": 4])
        }
        UIApplication.shared.isIdleTimerDisabled = UserDefaults.standard.bool(forKey: SettingKey.keepAwake)
        targetName = nil
    }

    /// Asks the light to listen for audio sync packets from the phone.
    func prepareLight(_ controller: DeviceController) {
        controller.configureAudioSyncReceive()
    }

    private func handle(_ frame: AudioFrame) {
        let gain = Float(sensitivity)
        level = min(1, frame.level * gain)
        bands = frame.bands.map { min(1, $0 * gain) }
        beat = frame.beat
        processor?.gain = gain

        guard mode == .pulse, let c = controller else { return }
        let now = Date()
        guard now.timeIntervalSince(lastPulseSend) > 0.06 else { return }
        lastPulseSend = now
        let minB = minBrightness / 100
        let bri = Int((minB + (1 - minB) * Double(level)) * 255)
        var patch: [String: Any] = ["bri": max(1, bri), "tt": 0]
        if !c.isOn { patch["on"] = true }
        if colorOnBeat && frame.beat {
            hue = (hue + 0.13).truncatingRemainder(dividingBy: 1)
            let col = RGBW(hsv: HSV(h: hue, s: 1, v: 1)).array(includeWhite: c.hasWhite)
            patch["seg"] = c.targetIDs.map { id -> [String: Any] in ["id": id, "col": [col]] }
        }
        c.sendRealtime(patch)
    }
}

struct AudioFrame {
    var level: Float
    var bands: [Float]
    var beat: Bool
}

/// Runs on the audio thread: FFT, beat detection, and WLED Audio Sync packets.
final class AudioProcessor {
    var onFrame: ((AudioFrame) -> Void)?
    var gain: Float = 1

    private let engine = AVAudioEngine()
    private let fft = FFTAnalyzer(size: 1024)
    private var connection: NWConnection?
    private var frameCounter: UInt8 = 0
    private var smooth: Float = 0
    private var agcPeak: Float = 0.05
    private var bandPeaks = [Float](repeating: 0.02, count: 16)
    private var energyHistory: [Float] = []
    private var lastBeat = Date.distantPast

    init(udpHost: String?) {
        if let udpHost, !udpHost.isEmpty {
            let c = NWConnection(host: NWEndpoint.Host(udpHost), port: 11_988, using: .udp)
            c.start(queue: DispatchQueue(label: "lumen.audiosync"))
            connection = c
        }
    }

    func start() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let sampleRate = Float(format.sampleRate)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.process(buffer, sampleRate: sampleRate)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        connection?.cancel()
        connection = nil
    }

    private func process(_ buffer: AVAudioPCMBuffer, sampleRate: Float) {
        guard let data = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }

        // Loudness (RMS) with simple automatic gain control.
        var rms: Float = 0
        vDSP_rmsqv(data, 1, &rms, vDSP_Length(count))
        agcPeak = max(rms, agcPeak * 0.995, 0.004)
        let normalized = min(1, (rms / agcPeak) * gain)
        smooth = smooth * 0.75 + normalized * 0.25

        // Frequency bands (16, like WLED's GEQ), each with its own slow peak follower.
        let mags = fft.magnitudes(data, count: count)
        let binHz = sampleRate / Float(fft.size)
        var bands = [Float](repeating: 0, count: 16)
        var majorPeakHz: Float = 0
        var majorPeakMag: Float = 0
        for i in 0..<16 {
            let lo = 60 * pow(Float(8000) / 60, Float(i) / 16)
            let hi = 60 * pow(Float(8000) / 60, Float(i + 1) / 16)
            let a = max(1, Int(lo / binHz)), b = max(a + 1, min(mags.count, Int(hi / binHz)))
            var sum: Float = 0
            var k = a
            while k < b {
                sum += mags[k]
                if mags[k] > majorPeakMag { majorPeakMag = mags[k]; majorPeakHz = Float(k) * binHz }
                k += 1
            }
            let avg = sum / Float(b - a)
            bandPeaks[i] = max(avg, bandPeaks[i] * 0.997, 0.0005)
            bands[i] = min(1, avg / bandPeaks[i] * gain)
        }

        // Beat: low-band energy jumps well above its recent average.
        let bass = (bands[0] + bands[1] + bands[2] + bands[3]) / 4
        energyHistory.append(bass)
        if energyHistory.count > 43 { energyHistory.removeFirst() }
        let avgEnergy = energyHistory.reduce(0, +) / Float(max(1, energyHistory.count))
        let now = Date()
        var beat = false
        if bass > avgEnergy * 1.35 && bass > 0.35 && now.timeIntervalSince(lastBeat) > 0.22 {
            beat = true
            lastBeat = now
        }

        sendAudioSync(raw: normalized * 255, smooth: smooth * 255, peak: beat, bands: bands,
                      magnitude: majorPeakMag * 1000, majorPeak: majorPeakHz)

        let frame = AudioFrame(level: smooth, bands: bands, beat: beat)
        DispatchQueue.main.async { [weak self] in self?.onFrame?(frame) }
    }

    /// WLED Audio Sync v2 packet (44 bytes, little-endian), as sent by the AudioReactive usermod.
    private func sendAudioSync(raw: Float, smooth: Float, peak: Bool, bands: [Float], magnitude: Float, majorPeak: Float) {
        guard let connection else { return }
        var p = Data(capacity: 44)
        p.append(contentsOf: Array("00002".utf8))
        p.append(0)                       // header terminator (6 bytes total)
        p.append(contentsOf: [0, 0])      // pressure / reserved
        p.appendFloat(raw)                // sampleRaw
        p.appendFloat(smooth)             // sampleSmth
        p.append(peak ? 1 : 0)            // samplePeak
        frameCounter &+= 1
        p.append(frameCounter)            // frameCounter
        for i in 0..<16 { p.append(UInt8(max(0, min(255, bands[i] * 255)))) }
        p.append(contentsOf: [0, 0])      // zeroCrossingCount
        p.appendFloat(magnitude)          // FFT_Magnitude
        p.appendFloat(majorPeak)          // FFT_MajorPeak
        connection.send(content: p, completion: .contentProcessed { _ in })
    }
}

private extension Data {
    mutating func appendFloat(_ value: Float) {
        var v = value.bitPattern.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
}

/// Real-input FFT using Accelerate.
final class FFTAnalyzer {
    let size: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private var window: [Float]

    init(size: Int) {
        self.size = size
        self.log2n = vDSP_Length(log2(Double(size)))
        self.setup = vDSP_create_fftsetup(vDSP_Length(log2(Double(size))), FFTRadix(kFFTRadix2))!
        var w = [Float](repeating: 0, count: size)
        vDSP_hann_window(&w, vDSP_Length(size), Int32(vDSP_HANN_NORM))
        self.window = w
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    /// Returns `size / 2` magnitudes.
    func magnitudes(_ samples: UnsafePointer<Float>, count: Int) -> [Float] {
        let half = size / 2
        var windowed = [Float](repeating: 0, count: size)
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(min(count, size)))

        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        var mags = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { cp in
                        vDSP_ctoz(cp, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                mags.withUnsafeMutableBufferPointer { mp in
                    vDSP_zvmags(&split, 1, mp.baseAddress!, 1, vDSP_Length(half))
                }
            }
        }
        let scale = 1 / Float(size)
        for i in 0..<half { mags[i] = sqrt(mags[i]) * scale }
        return mags
    }
}
