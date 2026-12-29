import SpotterAbout
import SwiftUI

/// One bundled license, readable with the remote: each paragraph is a focus stop with a visible highlight, so Down moves (and
/// scrolls) paragraph by paragraph to the end. Offline only; no external fallback. The loading and failed states are focusable
/// themselves so Menu always has a focused view; never wrap this screen in a focusable container, which keeps focus from the
/// paragraphs and stops the scrolling.
struct TVLicenseTextView: View {
    let resource: LicenseResource
    var tabBarFade: TVTabBarFadeController?

    private enum Phase: Equatable {
        case loading
        case loaded([String])
        case failed
    }

    @State private var phase = Phase.loading
    @FocusState private var focusedParagraph: Int?

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusable()
            case .loaded(let chunks):
                TVSettingsColumn {
                    ForEach(chunks.indices, id: \.self) { index in
                        // The proportional font keeps the license's own line breaks inside the column (monospaced did not).
                        TVSettingsNote(text: chunks[index].trimmingCharacters(in: .newlines), font: .footnote)
                            .modifier(TVSettingsTopRow(tabBarFade: index == 0 ? tabBarFade : nil))
                            .focused($focusedParagraph, equals: index)
                    }
                }
                .defaultFocus($focusedParagraph, 0)
                // The focused loading view is gone: claim the first paragraph.
                .onAppear { focusedParagraph = 0 }
            case .failed:
                ContentUnavailableView(AboutLookup.licenseFailureText, systemImage: "doc.questionmark")
                    .focusable()
            }
        }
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
