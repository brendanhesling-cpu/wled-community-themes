import SwiftUI
import UIKit

extension Notification.Name {
    static let lumenQuickAction = Notification.Name("lumenQuickAction")
    static let lumenDeviceShaken = Notification.Name("lumenDeviceShaken")
}

/// Receives Home Screen quick actions (long-press the app icon).
final class LumenAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem {
            QuickActionInbox.pending = item.type
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = LumenSceneDelegate.self
        return config
    }
}

final class LumenSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        NotificationCenter.default.post(name: .lumenQuickAction, object: shortcutItem.type)
        completionHandler(true)
    }
}

enum QuickActionInbox {
    /// A quick action used to launch the app, handled once the UI is up.
    static var pending: String?
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .lumenDeviceShaken, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}
