import SwiftUI

/// One Settings row's content: the title on the left, then an optional subdued summary and the trailing mark (a chevron for
/// a row that opens a screen, a checkmark for the selected choice). The marks are drawn shapes, never images, so the button's
/// accessibility name stays exactly `title` (on tvOS 27.2 an image child surfaced as an extra AX element).
struct TVSettingsRowLabel: View {
    enum Mark { case none, chevron, checkmark }

    let title: String
    var value: String?
    var mark = Mark.none
    @Environment(\.tvSettingsRowHeight) private var height

    var body: some View {
        HStack(spacing: height * 0.3) {
            Text(title)
            Spacer(minLength: height * 0.3)
            if let value {
                Text(value).foregroundStyle(.secondary)
            }
            switch mark {
            case .none: EmptyView()
            case .chevron:
                TVSettingsGlyph(kind: .chevron)
                    .stroke(.secondary, style: StrokeStyle(lineWidth: height * 0.055, lineCap: .round, lineJoin: .round))
                    .frame(width: height * 0.16, height: height * 0.3)
            case .checkmark:
                TVSettingsGlyph(kind: .checkmark)
                    .stroke(style: StrokeStyle(lineWidth: height * 0.065, lineCap: .round, lineJoin: .round))
                    .frame(width: height * 0.34, height: height * 0.28)
            }
        }
    }
}
