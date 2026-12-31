import Playback
import SwiftUI

/// Draws the selected subtitle over the video, only while Spotter owns it (`.overlay`). The timeline ticks at
/// 10 Hz only in that state; otherwise nothing is scheduled. Never takes touches and is hidden from VoiceOver
/// (the spoken content is the stream's own audio).
struct PlayerSubtitleOverlay: View {
    let controller: PlaybackController
    /// Space kept below the text; the TV player raises it while its controls are showing.
    var bottomInset: CGFloat = 56
    /// Space a positioned picture must leave free at the bottom. Zero keeps it exactly where the stream put it; the
    /// TV player raises it while its controls are showing.
    var pictureClearance: CGFloat = 0

    var body: some View {
        if controller.subtitleOwnership == .overlay {
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let lines = PlaybackSubtitleTimeline.visible(controller.subtitleFrame())
                ZStack {
                    VStack(spacing: 4) {
                        Spacer()
                        ForEach(lines) { line in
                            if case .text(let text) = line.content {
                                Text(text)
                                    .font(.title3.weight(.semibold))
                                    .multilineTextAlignment(.center)
                                    .foregroundStyle(.white)
                                    .shadow(color: .black, radius: 2)
                                    .padding(.horizontal, 24)
                            }
                        }
                    }
                    .padding(.bottom, bottomInset)
                    ForEach(lines) { line in
                        if case .image(let image, let position) = line.content {
                            PlayerSubtitleImage(
                                image: image, position: position, bottomInset: bottomInset, clearance: pictureClearance)
                        }
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// An image cue. A rect inside the unit square is a fraction of the container; anything else (pixel units whose
/// canvas the seam does not carry) is drawn bottom-centered, fitted to the width.
private struct PlayerSubtitleImage: View {
    let image: CGImage
    let position: CGRect
    let bottomInset: CGFloat
    let clearance: CGFloat

    var body: some View {
        let picture = Image(decorative: image, scale: 1).resizable()
        if position.maxX <= 1, position.maxY <= 1, position.width > 0, position.height > 0 {
            Color.clear
                .containerRelativeFrame([.horizontal, .vertical]) { length, axis in
                    axis == .horizontal
                        ? length * position.minX
                        : PlayerSubtitlePlacement.top(of: position, in: length, clearance: clearance)
                }
                .overlay(alignment: .bottomTrailing) {
                    picture
                        .containerRelativeFrame([.horizontal, .vertical]) { length, axis in
                            length * (axis == .horizontal ? position.width : position.height)
                        }
                        .alignmentGuide(.trailing) { $0[.leading] }
                        .alignmentGuide(.bottom) { $0[.top] }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack {
                Spacer()
                picture.scaledToFit().frame(maxWidth: .infinity).padding(.bottom, bottomInset)
            }
        }
    }
}

/// Where a positioned picture cue starts, measured from the top of the container.
enum PlayerSubtitlePlacement {
    /// The stream's own position, moved up only as far as needed to leave `clearance` free and never past the top.
    nonisolated static func top(of position: CGRect, in height: CGFloat, clearance: CGFloat) -> CGFloat {
        let top = height * position.minY
        guard clearance > 0 else { return top }
        return max(0, min(top, height - clearance - height * position.height))
    }
}
