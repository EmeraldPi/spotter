import SwiftUI
import SpotterFeed
import SpotterModels

struct FilterChipRow: View {
    @Binding var filter: FeedFilter
    let availableSports: [Sport]

    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                Button {
                    filter.favoritesOnly.toggle()
                } label: {
                    Label("Favorites", systemImage: filter.favoritesOnly ? "star.fill" : "star")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.glass(filter.favoritesOnly ? .regular.tint(.accentColor.opacity(0.5)) : .regular))
                .accessibilityLabel("Favorites")
                .accessibilityAddTraits(filter.favoritesOnly ? .isSelected : [])

                Button {
                    filter.liveOnly.toggle()
                } label: {
                    Label("Live", systemImage: "circle.fill")
                        .labelStyle(LiveChipLabelStyle())
                }
                .buttonStyle(.glass(filter.liveOnly ? .regular.tint(.red.opacity(0.5)) : .regular))
                .accessibilityAddTraits(filter.liveOnly ? .isSelected : [])

                ForEach(availableSports, id: \.self) { sport in
                    let isSelected = filter.sport == sport
                    Button {
                        filter.sport = isSelected ? nil : sport
                    } label: {
                        Label(sport.displayName, systemImage: sport.symbolName)
                    }
                    .buttonStyle(.glass(isSelected ? .regular.tint(.accentColor.opacity(0.5)) : .regular))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }
}

private struct LiveChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 8)).foregroundStyle(.red)
            configuration.title
        }
    }
}
