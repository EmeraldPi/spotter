import SwiftUI
import SpotterModels

struct AlsoInTags: View {
    let kinds: [MatchKind]

    var body: some View {
        if !kinds.isEmpty {
            HStack(spacing: 6) {
                ForEach(kinds, id: \.self) { kind in
                    Text("Also in \(StreamKindSelection.title(for: kind))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.fill.tertiary, in: .capsule)
                }
            }
            .accessibilityHidden(true)
        }
    }
}
