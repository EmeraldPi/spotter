import SwiftUI

/// One player's games in one set, with the tiebreak points beside a lost 7-6 set.
struct TennisSetCell: View {
    let games: Int
    let won: Bool
    let tie: Int?

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if won {
                Text("\(games)").bold().foregroundStyle(Color.primary)
            } else {
                Text("\(games)")
            }
            if let tie { Text("\(tie)").font(.caption2) }
        }
        .lineLimit(1)
        .frame(minHeight: 22)
    }
}
