import SwiftUI

/// An address field of the source editor, set up for the tvOS URL keyboard.
struct TVSourceURLField: View {
    let title: String
    let prompt: String
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text, prompt: Text(verbatim: prompt))
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.URL)
            .accessibilityLabel(title)
            .modifier(TVSourceFieldFill())
    }
}
