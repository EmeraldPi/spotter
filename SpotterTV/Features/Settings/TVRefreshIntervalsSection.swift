import SpotterModels
import SwiftUI

/// The two refresh-interval rows with "−" / "+" buttons (a stepper has no tvOS control). Each press is one click and goes
/// through the store's setter, so the sibling value is kept and an out-of-range value never persists.
struct TVRefreshIntervalsSection: View {
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let intervals = preferencesStore.preferences.refreshIntervals
        Section {
            row(
                title: "Channel refresh interval", noun: "channel", hours: intervals.channelsHours,
                range: SourceRefreshIntervals.channelsHoursRange
            ) { preferencesStore.setChannelRefreshHours($0) }
            row(
                title: "Guide refresh interval", noun: "guide", hours: intervals.guideHours,
                range: SourceRefreshIntervals.guideHoursRange
            ) { preferencesStore.setGuideRefreshHours($0) }
        } header: {
            Text("Source Refresh")
        } footer: {
            Text("Spotter checks for stale channel lists and guides when it launches, when it returns to the foreground and after you change these values. You can still refresh any source manually from Sources. Live scores keep their own polling and are not affected.")
        }
    }

    private func row(
        title: LocalizedStringKey, noun: String, hours: Int, range: ClosedRange<Int>, set: @escaping (Int) -> Void
    ) -> some View {
        // Not `LabeledContent`: on tvOS it prefixed every child's accessibility label with the row title
        // ("Channel refresh interval, Decrease channel refresh interval"), so the buttons were not named for what they do.
        HStack {
            Text(title)
            Spacer()
            HStack(spacing: 20) {
                Button { set(TVHourStepper.stepped(hours, by: -1, in: range)) } label: {
                    Label("Decrease \(noun) refresh interval", systemImage: "minus").labelStyle(.iconOnly)
                }
                .disabled(hours <= range.lowerBound)
                Text(hoursText(hours))
                Button { set(TVHourStepper.stepped(hours, by: 1, in: range)) } label: {
                    Label("Increase \(noun) refresh interval", systemImage: "plus").labelStyle(.iconOnly)
                }
                .disabled(hours >= range.upperBound)
            }
            .buttonStyle(.bordered)
        }
        // A full-width section so Down from the rows above reaches the buttons at the trailing edge (geometric focus skipped them).
        .frame(maxWidth: .infinity)
        .focusSection()
    }

    private func hoursText(_ hours: Int) -> String {
        Duration.seconds(hours * 3600).formatted(.units(allowed: [.hours], width: .wide))
    }
}
