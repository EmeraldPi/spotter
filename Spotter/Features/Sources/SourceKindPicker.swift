import SpotterModels
import SwiftUI

struct SourceKindPicker: View {
    @Binding var kind: SourceKind

    var body: some View {
        Picker("Type", selection: $kind) {
            Text("M3U Playlist").tag(SourceKind.m3u)
            Text("Xtream Codes").tag(SourceKind.xtream)
        }
        .pickerStyle(.segmented)
    }
}
