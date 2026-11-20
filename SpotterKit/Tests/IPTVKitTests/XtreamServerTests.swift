import Foundation
import Testing
import SpotterModels
@testable import IPTVKit

@Suite struct XtreamServerTests {
    @Test(arguments: [
        ("host:8080", "http://host:8080"),
        ("https://h.tv/player_api.php?x", "https://h.tv"),
        ("http://h.tv:80/sub/", "http://h.tv:80/sub"),
        ("  HOST.tv  ", "http://host.tv"),
        ("http://u:p@h.tv/get.php?username=u&password=p", "http://h.tv"),
        ("http://h.tv/sub/xmltv.php", "http://h.tv/sub"),
        ("http://[2001:db8::1]:8080/portal", "http://[2001:db8::1]:8080/portal"),
        ("[2001:db8::1]", "http://[2001:db8::1]"),
    ])
    func normalizes(input: String, expected: String) throws {
        #expect(try XtreamServer.normalize(input).absoluteString == expected)
    }

    @Test(arguments: ["ftp://x", "", "   ", "http://"])
    func rejects(input: String) {
        #expect(throws: SourceProblem.invalidAddress) { try XtreamServer.normalize(input) }
    }
}
