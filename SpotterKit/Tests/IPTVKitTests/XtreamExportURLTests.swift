import Foundation
import Testing
@testable import IPTVKit

@Suite struct XtreamExportURLTests {
    @Test func ownerShapedURL() throws {
        let found = try #require(XtreamExportURL.credentials(
            in: "http://h.example.com:8080/get.php?username=u&password=p&type=m3u_plus&output=ts"))
        #expect(found.server.absoluteString == "http://h.example.com:8080")
        #expect(found.username == "u")
        #expect(found.password == "p")
    }

    @Test func https() throws {
        let found = try #require(XtreamExportURL.credentials(in: "https://h.example.com/get.php?username=u&password=p"))
        #expect(found.server.absoluteString == "https://h.example.com")
    }

    @Test func caseInsensitiveFileAndNames() throws {
        let found = try #require(XtreamExportURL.credentials(in: "http://h.example.com/GET.PHP?USERNAME=u&Password=p"))
        #expect(found.username == "u")
        #expect(found.password == "p")
    }

    @Test func surroundingWhitespaceAndNewline() throws {
        let found = try #require(XtreamExportURL.credentials(
            in: "  http://h.example.com/get.php?username=u&password=p\n"))
        #expect(found.server.absoluteString == "http://h.example.com")
    }

    @Test func ipv6Host() throws {
        let found = try #require(XtreamExportURL.credentials(
            in: "http://[2001:db8::1]:8080/get.php?username=u&password=p"))
        #expect(found.server.absoluteString == "http://[2001:db8::1]:8080")
    }

    @Test func basePathIsKept() throws {
        let found = try #require(XtreamExportURL.credentials(
            in: "http://h.example.com:8080/portal/get.php?username=u&password=p"))
        #expect(found.server.absoluteString == "http://h.example.com:8080/portal")
    }

    @Test(arguments: [
        "http://h.example.com/get.php?username=u",
        "http://h.example.com/get.php?username=u&password=",
        "http://h.example.com/get.php?username=&password=p",
        "http://h.example.com/playlist.m3u",
        "http://h.example.com/playlist.m3u?username=u&password=p",
        "not a url",
        "",
    ])
    func rejects(input: String) {
        #expect(XtreamExportURL.credentials(in: input) == nil)
    }

    @Test(arguments: [
        ("pa+ss", "pa ss"),
        ("pa%2Bss", "pa+ss"),
        ("pa%20ss", "pa ss"),
    ])
    func formStyleDecoding(raw: String, expected: String) throws {
        let found = try #require(XtreamExportURL.credentials(
            in: "http://h.example.com/get.php?username=\(raw)&password=\(raw)"))
        #expect(found.password == expected)
        #expect(found.username == expected)
    }

    @Test(arguments: [
        "http://h.example.com/get.php?username=a&username=b&password=p",
        "http://h.example.com/get.php?username=u&password=p&PASSWORD=q",
    ])
    func duplicateKeysAreRejected(input: String) {
        #expect(XtreamExportURL.credentials(in: input) == nil)
    }

    @Test func percentEncodedPasswordIsDecoded() throws {
        let found = try #require(XtreamExportURL.credentials(
            in: "http://h.example.com/get.php?username=u%20v&password=p%26q%3D%2B"))
        #expect(found.username == "u v")
        #expect(found.password == "p&q=+")
    }
}
