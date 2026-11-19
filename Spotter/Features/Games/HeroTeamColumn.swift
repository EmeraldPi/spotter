import SwiftUI
import SpotterModels

struct HeroTeamColumn: View {
    let competitor: Competitor

    var body: some View {
        VStack(spacing: 6) {
            TeamLogoView(competitor: competitor, size: 52)
            Text(competitor.abbreviation)
                .font(.subheadline.weight(.semibold))
        }
        .frame(minWidth: 56)
    }
}
