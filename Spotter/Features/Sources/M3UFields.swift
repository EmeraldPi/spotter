import SwiftUI

struct M3UFields: View {
    @Binding var url: String

    var body: some View {
        TextField("Playlist URL", text: $url)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.URL)
    }
}
