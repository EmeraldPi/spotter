import SwiftUI

struct GuideOverrideField: View {
    @Binding var url: String

    var body: some View {
        TextField("Guide URL (optional)", text: $url)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.URL)
    }
}
