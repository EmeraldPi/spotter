enum ComingSoonAlert: Hashable {
    case playback(String)
    case multiview

    var title: String {
        switch self {
        case .playback: "Playback is coming soon"
        case .multiview: "Multiview is coming soon"
        }
    }

    var message: String {
        switch self {
        case .playback(let channel): "Playing \(channel) arrives in the next update."
        case .multiview: "Watching several games at once arrives in the next update."
        }
    }
}

import SwiftUI

extension View {
    func comingSoonAlert(_ alert: Binding<ComingSoonAlert?>) -> some View {
        self.alert(
            alert.wrappedValue?.title ?? "",
            isPresented: Binding(get: { alert.wrappedValue != nil }, set: { if !$0 { alert.wrappedValue = nil } }),
            presenting: alert.wrappedValue
        ) { _ in
            Button("OK") {}
        } message: { alert in
            Text(alert.message)
        }
    }
}
