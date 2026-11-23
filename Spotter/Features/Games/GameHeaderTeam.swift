import SwiftUI
import SpotterModels

struct GameHeaderTeam: View {
    let competitor: Competitor
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let isFavorite = preferencesStore.preferences.isFavorite(competitor.key)
        VStack(spacing: 8) {
            TeamLogoView(competitor: competitor, size: 72)
            // Two columns share the header width: at accessibility sizes the short name shrinks to fit
            // instead of breaking mid-word (the full name stays in the VoiceOver summary).
            Text(typeSize.isAccessibilitySize ? competitor.shortName : competitor.displayName)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : nil)
                .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.5 : 1)
            Button {
                preferencesStore.toggleFavorite(competitor.favoriteTeam)
            } label: {
                Label(isFavorite ? "Unfavorite \(competitor.shortName)" : "Favorite \(competitor.shortName)",
                    systemImage: isFavorite ? "star.fill" : "star")
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(isFavorite ? Color.yellow : Color.white)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
    }
}
