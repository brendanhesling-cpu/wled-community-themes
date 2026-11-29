import ActivityKit
import SwiftUI
import WidgetKit

struct SleepTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SleepTimerAttributes.self) { context in
            let tint = (RGBW(hex: context.attributes.colorHex) ?? RGBW(r: 255, g: 160, b: 60)).color
            HStack(spacing: 14) {
                Image(systemName: "moon.zzz.fill")
                    .font(.title2)
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.deviceName).font(.headline)
                    Text("Fading to sleep").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(timerInterval: Date()...max(Date(), context.state.endDate), countsDown: true)
                    .font(.title2.monospacedDigit().weight(.semibold))
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 110)
            }
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.6))
        } dynamicIsland: { context in
            let tint = (RGBW(hex: context.attributes.colorHex) ?? RGBW(r: 255, g: 160, b: 60)).color
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.deviceName, systemImage: "moon.zzz.fill")
                        .foregroundStyle(tint)
                        .font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: Date()...max(Date(), context.state.endDate), countsDown: true)
                        .monospacedDigit()
                        .font(.headline)
                        .frame(maxWidth: 80)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Sleep timer running").font(.caption).foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: "moon.zzz.fill").foregroundStyle(tint)
            } compactTrailing: {
                Text(timerInterval: Date()...max(Date(), context.state.endDate), countsDown: true)
                    .monospacedDigit()
                    .frame(maxWidth: 46)
            } minimal: {
                Image(systemName: "moon.zzz.fill").foregroundStyle(tint)
            }
        }
    }
}
