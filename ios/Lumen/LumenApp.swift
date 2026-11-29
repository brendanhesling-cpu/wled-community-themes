import SwiftUI
import AppIntents

@main
struct LumenApp: App {
    @UIApplicationDelegateAdaptor(LumenAppDelegate.self) private var appDelegate
    @StateObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppSettings.register()
        _model = StateObject(wrappedValue: AppModel())
        LumenShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onOpenURL { url in handle(url) }
                .onReceive(NotificationCenter.default.publisher(for: .lumenQuickAction)) { note in
                    if let type = note.object as? String { handleQuickAction(type) }
                }
                .onReceive(NotificationCenter.default.publisher(for: .lumenDeviceShaken)) { _ in
                    if UserDefaults.standard.bool(forKey: SettingKey.shakeToShuffle) {
                        model.selected?.randomEffect()
                        Haptics.success()
                    }
                }
                .task {
                    if let pending = QuickActionInbox.pending, pending != "lumen.music" {
                        QuickActionInbox.pending = nil
                        handleQuickAction(pending)
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.enterForeground()
            case .background: model.enterBackground()
            default: break
            }
        }
    }

    private func handleQuickAction(_ type: String) {
        switch type {
        case "lumen.allOff": model.setPowerAll(false)
        case "lumen.allOn": model.setPowerAll(true)
        case "lumen.music": model.tab = .control
        default: break
        }
    }

    /// Widgets open `lumen://device/<uuid>`.
    private func handle(_ url: URL) {
        guard url.scheme == "lumen" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.host == "device", let first = parts.first, let id = UUID(uuidString: first),
           let d = model.devices.first(where: { $0.id == id }) {
            model.select(d)
        }
    }
}
