import SpotterAbout
import SwiftUI

/// One bundled license, verbatim, readable with the remote: the text is split into paragraphs and each is focusable, so Down
/// moves focus (and scrolls) paragraph by paragraph to the end. Offline only; no external fallback.
struct TVLicenseTextView: View {
    let resource: LicenseResource

    private enum Phase: Equatable {
        case loading
        case loaded([String])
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
            case .loaded(let chunks):
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(chunks.indices, id: \.self) { index in
                        Text(verbatim: chunks[index])
                            .font(.footnote.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .focusable()
                            .accessibilityIdentifier(index == chunks.count - 1 ? "license-last-paragraph" : "license-paragraph.\(index)")
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 24)
            case .failed:
                ContentUnavailableView(AboutLookup.licenseFailureText, systemImage: "doc.questionmark")
            }
        }
        .navigationTitle(resource.title)
        .task(id: resource) {
            phase = .loading
            do {
                let text = try await LicenseBundle.text(for: resource)
                guard !Task.isCancelled else { return }
                phase = .loaded(TVLicenseParagraphs.split(text))
            } catch {
                guard !Task.isCancelled else { return }
                phase = .failed
            }
        }
    }
}
