import Playback
import SwiftUI

/// A tile's channel name and buttons. Every tile has them while the controls are up, because focus moves straight from
/// one tile's buttons to the next; they are only drawn on the tile that has focus.
struct TVMultiviewTileControls: View {
    let tile: MultiviewTile
    let layout: MultiviewLayout
    let isAudible: Bool
    let isPinned: Bool
    var focus: FocusState<TVMultiviewFocus?>.Binding
    let onAction: (TVTileAction) -> Void
    @Environment(PlaybackCoordinator.self) private var coordinator

    /// Just visible enough to keep the buttons focusable: a view at zero opacity can lose that.
    private static let unfocusedOpacity = 0.011

    var body: some View {
        let controller = tile.controller
        let isShown = focus.wrappedValue?.tileID == tile.id
        let isPlayable = coordinator.multiview.isPlayable(tileID: tile.id)
        // Over the big tile's lower part sit the small ones, so its focus area is only the button row there.
        let isUnderOthers = layout == .focus && isPinned
        ZStack {
            Color.black.opacity(isShown ? 0.5 : 0)
            VStack(alignment: .leading, spacing: 4) {
                Text(controller.currentCandidate.channel.name)
                    .font(.system(size: 26, weight: .semibold))
                    .lineLimit(1)
                if controller.status == .failed {
                    Text(controller.problem?.message ?? PlaybackProblem.unsupported.message)
                        .font(.system(size: 20))
                        .lineLimit(1)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(isShown ? 1 : 0)
            HStack(alignment: .top, spacing: 8) {
                ForEach(actions, id: \.self) { action in
                    let isDimmed = action.isDimmed(isAudible: isAudible, isPinned: isPinned, isPlayable: isPlayable)
                    Button(action.title, systemImage: action.systemImage(isPinned: isPinned)) {
                        onAction(action)
                    }
                    .buttonStyle(TVMultiviewButtonStyle(showsTitle: true, isDimmed: isDimmed))
                    .focused(focus, equals: .tile(tile.id, action))
                    .accessibilityAddTraits(isDimmed && action != .unmute || isAudible && action == .unmute ? .isSelected : [])
                }
            }
            .opacity(isShown ? 1 : Self.unfocusedOpacity)
            .offset(y: 16)
            .frame(maxWidth: .infinity, maxHeight: isUnderOthers ? nil : .infinity)
            .focusSection()
        }
        .foregroundStyle(.white)
    }

    private var actions: [TVTileAction] {
        TVTileAction.actions(for: tile, in: coordinator.multiview)
    }
}

extension TVTileAction {
    @MainActor static func actions(for tile: MultiviewTile, in session: MultiviewSession) -> [TVTileAction] {
        actions(
            status: tile.controller.status, canStartCurrentCandidate: tile.controller.canStartCurrentCandidate,
            hasNextStream: session.hasNextStream(tileID: tile.id), layout: session.layout)
    }
}
