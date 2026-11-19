import Foundation
import Testing

@testable import ESPNClient

@Suite struct ESPNDateParserTests {
    @Test func acceptsAllDocumentedVariants() {
        let expected = Date(timeIntervalSince1970: 1_794_963_600)  // 2026-11-18T01:00:00Z
        #expect(ESPNDateParser.parse("2026-11-18T01:00Z") == expected)
        #expect(ESPNDateParser.parse("2026-11-18T01:00:00Z") == expected)
        #expect(ESPNDateParser.parse("2026-11-18T01:00:00.500Z") == expected.addingTimeInterval(0.5))
        #expect(ESPNDateParser.parse("garbage") == nil)
        #expect(ESPNDateParser.parse(nil) == nil)
    }
}
