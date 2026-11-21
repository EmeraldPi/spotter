import CryptoKit
import Foundation
import Testing
@testable import SpotterAbout

@Suite struct LicenseBundleTests {
    static let expected: [LicenseResource: (String, String)] = [
        .spotter: ("Spotter-LICENSE.txt", "959cc661237cb1a439f90c66f9c3d7070733f23365199beab78da8a5636c449b"),
        .gpl3: ("GPL-3.0.txt", "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986"),
        .aetherEngine: ("AetherEngine-LICENSE.txt", "18100902a54f56b75111b14242769c1671ecc1995376f8dbcc3e2e026ddbea9d"),
        .lgpl21: ("LGPL-2.1.txt", "246041b6ecf9bc32d718a62c57877c78b5eb397b6467e74ed7ae2626ab189c30"),
        .dav1d: ("dav1d.BSD-2-Clause.txt", "b327887de263238deaa80c34cdd2ff3e0ba1d35db585ce14a37ce3e74ee389e9"),
        .zimg: ("zimg.WTFPL.txt", "7637386b5f81e8a719ca336233149005e5fa28b5e6054ea7b67de49355b0ad40"),
        .libzvbiMIT: ("libzvbi-ure.MIT.txt", "b1c0bef2fac6f9f2314fa713137f911eaf26fbe0173e030d0938d5952f4fab15"),
        .libdovi: ("LibDovi-LICENSE.txt", "9e5f48717b1db7f77b7c2d59bd283b4fe974c19cae747a6dfa7f5d26797cd2ea"),
        .anime4k: ("Anime4K.MIT.txt", "7cd29c5f918f4e24b2ad4e8fbe27d7e98b010bc9aadd63e49bab51a78964cc3e"),
    ]

    @Test func tableCoversEveryResource() {
        #expect(Self.expected.count == LicenseResource.allCases.count)
        for r in LicenseResource.allCases { #expect(Self.expected[r]?.0 == r.filename) }
    }

    @Test(arguments: LicenseResource.allCases)
    func bytesMatchPinnedHash(resource: LicenseResource) async throws {
        let text = try await LicenseBundle.text(for: resource)
        #expect(!text.isEmpty)
        let digest = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        #expect(digest == Self.expected[resource]?.1)
    }

    @Test func noticesAreNotTruncated() async throws {
        let anime = try await LicenseBundle.text(for: .anime4k)
        #expect(anime.hasPrefix("MIT License\n\nCopyright (c) 2019-2021 bloc97"))
        #expect(anime.hasSuffix("SOFTWARE.\n"))
        let dovi = try await LicenseBundle.text(for: .libdovi)
        #expect(dovi.contains("quietvoid"))
        let gpl = try await LicenseBundle.text(for: .gpl3)
        #expect(gpl.contains("GNU GENERAL PUBLIC LICENSE"))
        let spotter = try await LicenseBundle.text(for: .spotter)
        #expect(spotter.hasSuffix(gpl))
    }
}
