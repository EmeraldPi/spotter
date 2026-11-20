import SwiftUI

struct SourcesBanner: View {
    var text: LocalizedStringKey = "Add an IPTV source to find streams"
    @Environment(\.openTab) private var openTab

    var body: some View {
        Button {
            openTab(.sources)
        } label: {
            HStack {
                Image(systemName: "antenna.radiowaves.left.and.right")
                Text(text)
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(.fill.tertiary, in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
