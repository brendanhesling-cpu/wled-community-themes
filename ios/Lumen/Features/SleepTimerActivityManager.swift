import ActivityKit
import Foundation

/// Starts and ends the sleep-timer Live Activity.
@MainActor
enum SleepTimerActivityManager {
    static func start(device: SavedDevice, minutes: Int, color: RGBW) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        end(deviceID: device.id)
        let end = Date().addingTimeInterval(TimeInterval(max(1, minutes) * 60))
        let attributes = SleepTimerAttributes(deviceID: device.id.uuidString, deviceName: device.name, colorHex: color.hex)
        let content = ActivityContent(state: SleepTimerAttributes.ContentState(endDate: end), staleDate: end)
        _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
    }

    static func end(deviceID: UUID) {
        for activity in Activity<SleepTimerAttributes>.activities where activity.attributes.deviceID == deviceID.uuidString {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Keeps the activity in step with what the light reports.
    static func sync(device: SavedDevice, state: WLEDState?) {
        let running = Activity<SleepTimerAttributes>.activities.contains { $0.attributes.deviceID == device.id.uuidString }
        if running && state?.nl?.on != true { end(deviceID: device.id) }
    }
}
