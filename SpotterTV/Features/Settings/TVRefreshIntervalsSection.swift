import SpotterModels
import SwiftUI

/// The Source Refresh screen: a Channels and a Guide capsule, each with round "−" / "+" buttons around its value (a stepper
/// has no tvOS control), then the explanatory footer. Each press is one click and goes through the store's setter, so the
/// sibling value is kept and an out-of-range value never persists.
struct TVRefreshIntervalsSection: View {
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.tvSettingsRowHeight) private var height

    var body: some View {
        let intervals = preferencesStore.preferences.refreshIntervals
        row(
            title: "Channels", noun: "channel", hours: intervals.channelsHours,
            range: SourceRefreshIntervals.channelsHoursRange
        ) { preferencesStore.setChannelRefreshHours($0) }
        row(
            title: "Guide", noun: "guide", hours: intervals.guideHours, range: SourceRefreshIntervals.guideHoursRange
        ) { preferencesStore.setGuideRefreshHours($0) }
        Text("Spotter checks for stale channel lists and guides when it launches, when it returns to the foreground and after you change these values. You can still refresh any source manually from Sources. Live scores keep their own polling and are not affected.")
            .font(.callout)
            .foregroundStyle(palette.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, height * 0.45)
            .padding(.top, height * 0.2)
    }

    private var palette: TVSettingsPalette { TVSettingsPalette(colorScheme: colorScheme, reduceTransparency: reduceTransparency) }

    private func row(
        title: String, noun: String, hours: Int, range: ClosedRange<Int>, set: @escaping (Int) -> Void
    ) -> some View {
        // Not `LabeledContent`: on tvOS it prefixed every child's accessibility label with the row title, so the buttons
        // were not named for what they do.
        HStack(spacing: height * 0.3) {
            Text(title)
            Spacer(minLength: height * 0.3)
            Button { set(TVHourStepper.stepped(hours, by: -1, in: range)) } label: {
                Label("Decrease \(noun) refresh interval", systemImage: "minus").labelStyle(.iconOnly)
            }
            .disabled(hours <= range.lowerBound)
            Text(hoursText(hours))
                .monospacedDigit()
                .frame(minWidth: height * 2.4)
            Button { set(TVHourStepper.stepped(hours, by: 1, in: range)) } label: {
                Label("Increase \(noun) refresh interval", systemImage: "plus").labelStyle(.iconOnly)
            }
            .disabled(hours >= range.upperBound)
        }
        .buttonStyle(TVSettingsRowStyle(fillsWidth: false, circle: true))
        .font(.headline.weight(.medium))
        .foregroundStyle(palette.label)
        .padding(.leading, height * 0.45)
        .padding(.trailing, height * 0.07)
        .frame(maxWidth: .infinity, minHeight: height)
        .background(Capsule().fill(palette.row))
        // A full-width section so Down from the row above reaches the buttons at the trailing edge.
        .focusSection()
    }

    private func hoursText(_ hours: Int) -> String {
        Duration.seconds(hours * 3600).formatted(.units(allowed: [.hours], width: .wide))
    }
}
