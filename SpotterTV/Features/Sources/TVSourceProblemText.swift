import SwiftUI

/// A source problem inside a row: a darker red while the row is focused, so it stays readable on white.
struct TVSourceProblemText: View {
    let message: String
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        Text(message)
            .foregroundStyle(isFocused ? Color(red: 0.72, green: 0.05, blue: 0.05) : .red)
    }
}
