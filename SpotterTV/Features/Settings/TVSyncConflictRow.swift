import CloudSync
import SwiftUI

/// A quiet row (never an alert) for one conflicted connection field on tvOS: the sentence, then a "Use ‘…’" capsule and a
/// "Keep" capsule, each its own focus stop. The whole row is a full-width focus section so Down from the toggle above reaches
/// the buttons (geometric focus skipped narrow controls).
///
/// OWNER COPY REVIEW: copy comes from the shared `SyncStatusPresentation`.
struct TVSyncConflictRow: View {
    let conflict: SyncConflict
    let sourceName: String?
    let useOther: () -> Void
    let keep: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.tvSettingsRowHeight) private var height

    var body: some View {
        let palette = TVSettingsPalette(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        VStack(alignment: .leading, spacing: height * 0.3) {
            Text(SyncStatusPresentation.conflictText(conflict, sourceName: sourceName))
                .font(.callout)
                .foregroundStyle(palette.label)
            HStack(spacing: height * 0.3) {
                Button(SyncStatusPresentation.useOtherTitle(conflict), action: useOther)
                Button(SyncStatusPresentation.keepTitle, action: keep)
            }
            .buttonStyle(TVSettingsRowStyle(fillsWidth: false))
        }
        .padding(height * 0.4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: height * 0.5, style: .continuous).fill(palette.row))
        .focusSection()
    }
}
