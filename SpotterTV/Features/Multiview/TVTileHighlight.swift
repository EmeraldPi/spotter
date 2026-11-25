import SwiftUI

/// The focus highlight of a Multiview tile: a 6 pt white border and the teams/score strip. It is a sibling of the tile
/// button (never inside its label), so it is drawn exactly while the tile is highlighted and nowhere else.
///
/// The tile button collapses its children for accessibility (VoiceOver reads the full readout on the button), so under
/// DEBUG `-SpotterDemoContent` this view is exposed as its own element, `multiview-highlight.<index>`, whose label is the
/// channel and the strip's detail text. That makes it a *rendering* oracle: the element exists only while the overlay is
/// drawn. In production it is hidden from accessibility.
struct TVTileHighlight: View {
    let index: Int
    let channelName: String
    let scoreText: String
    let sourceName: String
    let isAudible: Bool
    let isMuted: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                MultiviewTileChrome(
                    channelName: channelName, scoreText: scoreText, sourceName: sourceName,
                    isAudible: isAudible, isMuted: isMuted)
            }
            .clipShape(.rect(cornerRadius: 12))
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.white, lineWidth: 6)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(channelName), \(MultiviewTileReadout.detail(scoreText: scoreText, sourceName: sourceName))")
        .accessibilityIdentifier("multiview-highlight.\(index)")
        .accessibilityHidden(!Self.exposesOracle)
    }

    private static var exposesOracle: Bool {
        #if DEBUG
        DemoContentArgument.isEnabled
        #else
        false
        #endif
    }
}
