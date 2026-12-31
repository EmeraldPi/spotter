import SwiftUI

/// What a tapped tile shows over its darkened video: the channel name, then Unmute, Replace, Close and (in the featured
/// layout) Pin. Unmute is dimmed on the tile with sound and Pin on the big one. Taps between buttons reach the tile.
struct MultiviewTileControls: View {
    let tileID: UUID
    let channelName: String
    let isAudible: Bool
    /// Nil hides Pin (every layout but the featured one).
    let isPinned: Bool?
    let onInteract: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).allowsHitTesting(false)
            VStack(spacing: 8) {
                Text(channelName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                ViewThatFits {
                    ForEach(MultiviewTileButtonSize.allCases, id: \.self) { size in
                        MultiviewTileButtonRow(
                            tileID: tileID, isAudible: isAudible, isPinned: isPinned, size: size, onInteract: onInteract)
                    }
                }
            }
            .padding(6)
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
