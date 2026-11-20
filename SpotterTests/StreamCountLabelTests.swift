import Testing
@testable import Spotter

struct StreamCountLabelTests {
    @Test func singularForOne() { #expect(StreamCountLabel.text(count: 1) == "1 stream") }
    @Test func pluralForMany() { #expect(StreamCountLabel.text(count: 3) == "3 streams") }
    @Test func nilForZero() { #expect(StreamCountLabel.text(count: 0) == nil) }
}
