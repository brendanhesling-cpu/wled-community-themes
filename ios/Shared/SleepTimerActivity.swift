import ActivityKit
import Foundation

/// Live Activity shown on the Lock Screen / Dynamic Island while a sleep timer runs.
struct SleepTimerAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var endDate: Date
    }

    var deviceID: String
    var deviceName: String
    var colorHex: String
}
