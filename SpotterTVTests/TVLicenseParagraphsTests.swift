import SpotterAbout
import Testing
@testable import SpotterTV

/// The remote-scrollable license reader splits each bundled license into paragraph chunks without changing a byte.
@Suite struct TVLicenseParagraphsTests {
    @Test(arguments: LicenseResource.allCases)
    func splitRoundTripsEveryBundledLicense(_ resource: LicenseResource) async throws {
        let text = try await LicenseBundle.text(for: resource)
        let chunks = TVLicenseParagraphs.split(text)
        #expect(chunks.joined() == text, "\(resource.id): the join is not byte-identical")
        #expect(chunks.count > 1, "\(resource.id): a single chunk cannot be scrolled")
        #expect(chunks.allSatisfy { !$0.isEmpty }, "\(resource.id): an empty chunk")
        for chunk in chunks.dropLast() {
            #expect(chunk.hasSuffix("\n\n"), "\(resource.id): a chunk does not end at a paragraph break")
        }
    }
}
