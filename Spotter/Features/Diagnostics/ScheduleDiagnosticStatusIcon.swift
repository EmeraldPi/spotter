import SwiftUI

/// The feed status as a shape and a color. Decorative: the text beside it says the same.
struct ScheduleDiagnosticStatusIcon: View {
    let status: ScheduleDiagnosticFeed.Status

    var body: some View {
        switch status {
        case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
        case .recovered: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red).accessibilityHidden(true)
        }
    }
}
