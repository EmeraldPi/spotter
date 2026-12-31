import SwiftUI

/// How large a tile's controls are; the largest that fits the tile is used.
enum MultiviewTileButtonSize: CaseIterable {
    case titled, icon, compact

    var diameter: CGFloat {
        switch self {
        case .titled: 44
        case .icon: 40
        case .compact: 32
        }
    }

    var spacing: CGFloat {
        switch self {
        case .titled: 10
        case .icon: 6
        case .compact: 4
        }
    }
}

/// A round tile control. Every label uses one size; a small tile shows icons only.
struct MultiviewTileButtonStyle: ButtonStyle {
    let size: MultiviewTileButtonSize
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(MultiviewTileLabelStyle(size: size))
            .foregroundStyle(.white)
            .contentShape(.rect)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
    }
}

private struct MultiviewTileLabelStyle: LabelStyle {
    let size: MultiviewTileButtonSize

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            configuration.icon
                .font(size == .compact ? .footnote.weight(.semibold) : .body.weight(.semibold))
                .frame(width: size.diameter, height: size.diameter)
                .background(.white.opacity(0.22), in: .circle)
            if size == .titled {
                configuration.title
                    .font(.caption2)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(minWidth: size == .titled ? 56 : size.diameter)
    }
}
