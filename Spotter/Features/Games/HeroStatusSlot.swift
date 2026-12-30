import SwiftUI
import SpotterModels

/// The trailing status in a hero card's header: live badge, delay notice, final detail, or nothing.
/// It always reserves the live badge's height, so cards in the Featured row match whatever their game's state.
struct HeroStatusSlot: View {
    let game: Game
    let isEffectivelyLive: Bool
    let isUpdateDelayed: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            LiveBadge(text: " ")
                .fixedSize()
                .frame(width: 0)
                .hidden()
            if isEffectivelyLive {
                LiveBadge(text: game.status.shortDetail)
            } else if isUpdateDelayed {
                Text("Update delayed")
                    .foregroundStyle(.white.opacity(0.8))
            } else if game.status.state == .final {
                Text(game.status.shortDetail)
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .font(.caption)
        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
    }
}
