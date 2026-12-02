import CloudSync
import SwiftUI

/// A quiet row (never an alert) for one conflicted connection field on tvOS: the sentence, then a bordered "Use ‘…’" button
/// and a bordered "Keep" button, each its own focus stop. The whole row is a full-width focus section so Down from the rows
/// above reaches the buttons (geometric focus skipped narrow trailing controls).
///
/// OWNER COPY REVIEW: copy comes from the shared `SyncStatusPresentation`.
struct TVSyncConflictRow: View {
    let conflict: SyncConflict
    let sourceName: String?
    let useOther: () -> Void
    let keep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(SyncStatusPresentation.conflictText(conflict, sourceName: sourceName))
            HStack(spacing: 20) {
                Button(SyncStatusPresentation.useOtherTitle(conflict), action: useOther)
                Button(SyncStatusPresentation.keepTitle, action: keep)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }
}
