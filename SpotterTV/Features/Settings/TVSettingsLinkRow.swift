import SwiftUI

/// A Settings capsule that opens another screen in the right column.
struct TVSettingsLinkRow: View {
    let title: String
    let detail: TVSettingsDetail

    var body: some View {
        NavigationLink(value: detail) {
            TVSettingsRowLabel(title: title, mark: .chevron)
        }
        .buttonStyle(TVSettingsRowStyle())
        .accessibilityLabel(title)
    }
}
