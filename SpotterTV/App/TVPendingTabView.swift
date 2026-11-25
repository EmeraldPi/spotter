import SwiftUI

/// Temporary placeholder for tabs not yet ported (deleted when the last tab lands). The optional oracle is a
/// non-visible accessibility value that DEBUG demo call sites use so UI tests can read what was handed to the tab.
struct TVPendingTabView: View {
    let title: String
    var oracleID: String?
    var oracleValue = ""

    var body: some View {
        if let oracleID {
            ContentUnavailableView(title, systemImage: "tv", description: Text("Coming in this phase."))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(oracleID)
                .accessibilityValue(oracleValue)
        } else {
            ContentUnavailableView(title, systemImage: "tv", description: Text("Coming in this phase."))
        }
    }
}
