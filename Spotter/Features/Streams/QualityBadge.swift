import SwiftUI
import SpotterModels

struct QualityBadge: View {
    let quality: StreamQuality

    var body: some View {
        if let text = Self.text(for: quality) {
            Text(text)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .overlay { RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.6), lineWidth: 1) }
                .accessibilityHidden(true)
        }
    }

    static func text(for quality: StreamQuality) -> String? {
        switch quality {
        case .uhd: "4K"
        case .fhd: "FHD"
        case .hd: "HD"
        case .sd, .unknown: nil
        }
    }
}
