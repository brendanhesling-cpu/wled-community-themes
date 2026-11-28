import SwiftUI
import AppIntents

@main
struct LumenApp: App {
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
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.enterForeground()
            case .background: model.enterBackground()
            default: break
            }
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
