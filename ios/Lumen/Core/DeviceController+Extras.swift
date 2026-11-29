import Foundation

/// Extra abilities used by music mode, camera sync, scenes, palettes and backups.
extension DeviceController {
    /// Fire-and-forget for high-rate updates (music / camera). Uses the
    /// WebSocket when open and never queues more than one HTTP request.
    func sendRealtime(_ patch: [String: Any]) {
        if let socket, socket.send(patch) { return }
        guard let client, !RealtimeGate.shared.isBusy(id) else { return }
        RealtimeGate.shared.setBusy(id, true)
        let deviceID = id
        Task {
            _ = try? await client.send(patch)
            RealtimeGate.shared.setBusy(deviceID, false)
        }
    }

    /// Turns on the AudioReactive usermod and sets it to receive audio sync.
    func configureAudioSyncReceive() {
        guard let client else { return }
        Task { [weak self] in
            do {
                let sync: [String: Any] = ["port": 11_988, "mode": 2]
                let audio: [String: Any] = ["enabled": true, "sync": sync]
                let usermods: [String: Any] = ["AudioReactive": audio]
                try await client.sendConfig(["um": usermods])
                _ = try? await client.send(["AudioReactive": ["enabled": true]])
                self?.toast = "Light is now listening to your phone."
                Haptics.success()
            } catch {
                self?.toast = "Couldn't change the light's audio settings."
                Haptics.warning()
            }
        }
    }

    /// A patch that recreates what this light is showing (used by scenes).
    func snapshotPatch(includeLayout: Bool = true) -> [String: Any]? {
        guard let state else { return nil }
        var patch: [String: Any] = ["on": state.isOn, "bri": max(1, state.brightness)]
        if let t = state.transition { patch["transition"] = t }
        patch["seg"] = state.segments.map { s -> [String: Any] in
            var d: [String: Any] = ["id": s.id, "on": s.isOn]
            if includeLayout {
                if let v = s.start { d["start"] = v }
                if let v = s.stop { d["stop"] = v }
                if let v = s.grp { d["grp"] = v }
                if let v = s.spc { d["spc"] = v }
                if let v = s.of { d["of"] = v }
                if let v = s.rev { d["rev"] = v }
                if let v = s.mi { d["mi"] = v }
            }
            if let v = s.bri { d["bri"] = v }
            if let v = s.fx { d["fx"] = v }
            if let v = s.sx { d["sx"] = v }
            if let v = s.ix { d["ix"] = v }
            if let v = s.pal { d["pal"] = v }
            if let v = s.c1 { d["c1"] = v }
            if let v = s.c2 { d["c2"] = v }
            if let v = s.c3 { d["c3"] = v }
            if let v = s.o1 { d["o1"] = v }
            if let v = s.o2 { d["o2"] = v }
            if let v = s.o3 { d["o3"] = v }
            if let v = s.cct { d["cct"] = v }
            if let v = s.col { d["col"] = v }
            return d
        }
        return patch
    }

    /// The main segment's look, in a form any other light can apply to its selected segments.
    func lookPatch() -> [String: Any]? {
        guard let state, let s = state.mainSegment else { return nil }
        var seg: [String: Any] = [:]
        if let v = s.fx { seg["fx"] = v }
        if let v = s.sx { seg["sx"] = v }
        if let v = s.ix { seg["ix"] = v }
        if let v = s.pal { seg["pal"] = v }
        if let v = s.c1 { seg["c1"] = v }
        if let v = s.c2 { seg["c2"] = v }
        if let v = s.c3 { seg["c3"] = v }
        if let v = s.col { seg["col"] = v }
        return ["on": state.isOn, "bri": max(1, state.brightness), "seg": seg]
    }

    func apply(look: [String: Any]) {
        send(look, refreshAfter: true)
    }

    func uploadPalette(slot: Int, stops: [(position: Int, color: RGBW)]) async -> Bool {
        guard let client else { return false }
        do {
            try await client.uploadPalette(slot: slot, stops: stops)
            try? await Task.sleep(nanoseconds: 600_000_000)
            await refreshCatalog()
            return true
        } catch {
            toast = "Couldn't save the palette to the light."
            return false
        }
    }

    func restorePresets(from data: Data) async -> Bool {
        guard let client else { return false }
        do {
            try await client.restorePresets(data)
            try? await Task.sleep(nanoseconds: 800_000_000)
            await reloadPresets()
            Haptics.success()
            toast = "Presets restored."
            return true
        } catch {
            toast = "That file couldn't be restored."
            Haptics.warning()
            return false
        }
    }

    /// Writes a backup file to a temporary folder and returns its URL.
    func makeBackupFile(config: Bool) async -> URL? {
        guard let client else { return nil }
        do {
            let data = config ? try await client.fetchConfigRaw() : try await client.fetchPresetsRaw()
            let safeName = device.name.replacingOccurrences(of: "/", with: "-")
            let stamp = Date().formatted(.iso8601.year().month().day())
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(safeName) \(config ? "settings" : "presets") \(stamp).json")
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            toast = "Couldn't download the backup."
            return nil
        }
    }
}

/// Tracks which lights have an HTTP realtime request in flight.
@MainActor
final class RealtimeGate {
    static let shared = RealtimeGate()
    private var busy: Set<UUID> = []
    func isBusy(_ id: UUID) -> Bool { busy.contains(id) }
    func setBusy(_ id: UUID, _ value: Bool) {
        if value { busy.insert(id) } else { busy.remove(id) }
    }
}
