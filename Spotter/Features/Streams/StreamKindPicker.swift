import SwiftUI
import SpotterModels

struct StreamKindPicker: View {
    @Binding var selection: MatchKind
    let matches: GameMatches

    var body: some View {
        Picker("Stream type", selection: $selection) {
            ForEach(MatchKind.allCases, id: \.self) { kind in
                Text("\(StreamKindSelection.title(for: kind)) · \(matches.list(kind).count)").tag(kind)
            }
        }
        .pickerStyle(.segmented)
    }
}
