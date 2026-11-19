import Foundation
import Testing
@testable import IPTVKit

@Suite struct XMLTVTimeTests {
    @Test func offsetsDescribeSameInstant() throws {
        let utc = try #require(XMLTVTime.parse("20261118193000 +0000"))
        let est = try #require(XMLTVTime.parse("20261118143000 -0500"))
        #expect(utc == est)
        #expect(utc.timeIntervalSince1970 == 1_795_030_200)
    }

    @Test func halfHourOffset() throws {
        let ist = try #require(XMLTVTime.parse("20261118190000 +0530"))
        let utc = try #require(XMLTVTime.parse("20261118133000 +0000"))
        #expect(ist == utc)
    }

    @Test func missingOffsetIsUTC() throws {
        #expect(XMLTVTime.parse("20261118193000") == XMLTVTime.parse("20261118193000 +0000"))
    }

    @Test func shortFormAccepted() throws {
        #expect(XMLTVTime.parse("202611181930") == XMLTVTime.parse("20261118193000 +0000"))
    }

    @Test func garbageIsNil() {
        #expect(XMLTVTime.parse("") == nil)
        #expect(XMLTVTime.parse("tomorrow") == nil)
        #expect(XMLTVTime.parse("2026111") == nil)
        #expect(XMLTVTime.parse("20261318193000") == nil)
        #expect(XMLTVTime.parse("20261118193000 +99") == nil)
    }
}
