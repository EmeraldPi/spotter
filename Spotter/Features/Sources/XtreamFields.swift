import SwiftUI

struct XtreamFields: View {
    @Binding var server: String
    @Binding var username: String
    @Binding var password: String
    let isEditing: Bool

    var body: some View {
        TextField("Server", text: $server)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.URL)
        TextField("Username", text: $username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.username)
        SecureField("Password", text: $password, prompt: Text(isEditing ? "Unchanged" : "Password"))
            .textContentType(.password)
    }
}
