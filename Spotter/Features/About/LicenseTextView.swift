import SpotterAbout
import SwiftUI

/// Shows one bundled license verbatim. Offline only; no external fallback.
struct LicenseTextView: View {
    let resource: LicenseResource

    private enum Phase: Equatable {
        case loading
        case loaded(String)
        case failed
    }

    @State private var phase = Phase.loading

    var body: some View {
        ScrollView {
            switch phase {
            case .loading:
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity)
                    .padding()
            case .loaded(let text):
                Text(verbatim: text)
                    .textSelection(.enabled)
                    .font(.footnote.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            case .failed:
                ContentUnavailableView(AboutLookup.licenseFailureText, systemImage: "doc.questionmark")
            }
        }
        .navigationTitle(resource.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: resource) {
            phase = .loading
            do {
                let text = try await LicenseBundle.text(for: resource)
                guard !Task.isCancelled else { return }
                phase = .loaded(text)
            } catch {
                guard !Task.isCancelled else { return }
                phase = .failed
            }
        }
    }
}

#Preview("GPL") {
    NavigationStack { LicenseTextView(resource: .gpl3) }
}

#Preview("Dark, large text") {
    NavigationStack { LicenseTextView(resource: .libzvbiMIT) }
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}
