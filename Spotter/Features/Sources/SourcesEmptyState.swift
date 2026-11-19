import SpotterModels
import SwiftUI

struct SourcesEmptyState: View {
    let problem: SourceProblem?
    let onAdd: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No sources yet", systemImage: "antenna.radiowaves.left.and.right")
        } description: {
            VStack(spacing: 8) {
                Text("Add an M3U playlist or an Xtream Codes login. Spotter shows streams only from services you already have.")
                if let problem {
                    Text(problem.message)
                        .foregroundStyle(.red)
                }
            }
        } actions: {
            Button("Add Source", action: onAdd)
                .buttonStyle(.borderedProminent)
        }
    }
}

#if DEBUG
#Preview("Sources – empty") {
    SourcesEmptyState(problem: nil, onAdd: {})
        .preferredColorScheme(.dark)
}
#endif
