import SwiftUI

struct RefreshIntervalsSettingsSection: View {
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let intervals = preferencesStore.preferences.refreshIntervals
        Section {
            Stepper(
                value: Binding(
                    get: { intervals.channelsHours },
                    set: { preferencesStore.setChannelRefreshHours($0) }),
                in: 1...168, step: 1
            ) {
                LabeledContent("Channel refresh interval", value: hoursText(intervals.channelsHours))
            }
            .accessibilityValue(hoursText(intervals.channelsHours))
            Stepper(
                value: Binding(
                    get: { intervals.guideHours },
                    set: { preferencesStore.setGuideRefreshHours($0) }),
                in: 1...24, step: 1
            ) {
                LabeledContent("Guide refresh interval", value: hoursText(intervals.guideHours))
            }
            .accessibilityValue(hoursText(intervals.guideHours))
        } header: {
            Text("Source Refresh")
        } footer: {
            Text("Spotter checks for stale channel lists and guides when it launches, when it returns to the foreground and after you change these values. You can still refresh any source manually from Sources. Live scores keep their own polling and are not affected.")
        }
    }

    private func hoursText(_ hours: Int) -> String {
        Duration.seconds(hours * 3600).formatted(.units(allowed: [.hours], width: .wide))
    }
}

#if DEBUG
#Preview("Refresh – light") {
    List { RefreshIntervalsSettingsSection() }
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
        .preferredColorScheme(.light)
}

#Preview("Refresh – dark, large text") {
    List { RefreshIntervalsSettingsSection() }
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}
#endif
