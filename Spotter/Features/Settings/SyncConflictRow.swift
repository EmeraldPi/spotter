import CloudSync
import SwiftUI

/// A quiet row (never an alert) for one conflicted connection field. Both choices are bordered buttons and are
/// mirrored as accessibility actions; the row reads as one element.
///
/// OWNER COPY REVIEW: copy comes from `SyncStatusPresentation`.
struct SyncConflictRow: View {
    let conflict: SyncConflict
    let sourceName: String?
    let useOther: () -> Void
    let keep: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let text = SyncStatusPresentation.conflictText(conflict, sourceName: sourceName)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 10) {
            Text(text)
            layout {
                Button(SyncStatusPresentation.useOtherTitle(conflict), action: useOther)
                Button(SyncStatusPresentation.keepTitle, action: keep)
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAction(named: Text(SyncStatusPresentation.useOtherTitle(conflict)), useOther)
        .accessibilityAction(named: Text(SyncStatusPresentation.keepTitle), keep)
    }
}

#if DEBUG
#Preview("Conflict – default") {
    List {
        SyncConflictRow(
            conflict: SyncPreviewData.conflict, sourceName: "Home Xtream", useOther: {}, keep: {})
    }
}

#Preview("Conflict – AX5, dark") {
    List {
        SyncConflictRow(
            conflict: SyncPreviewData.conflict, sourceName: "Home Xtream", useOther: {}, keep: {})
    }
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
}
#endif
