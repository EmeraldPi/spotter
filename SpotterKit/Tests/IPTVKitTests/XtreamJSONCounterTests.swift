import Foundation
import Testing
@testable import IPTVKit

@Suite struct XtreamJSONCounterTests {
    func count(_ text: String) -> Int {
        var counter = XtreamJSONCounter()
        counter.feed(Data(text.utf8))
        return counter.objects
    }

    static let three = #"[{"a":1},{"b":"x"},{"c":[1,2]}]"#

    @Test func emptyArray() { #expect(count("[]") == 0) }
    @Test func topLevelObjectCountsNothing() { #expect(count(#"{"user_info":{"auth":1}}"#) == 0) }
    @Test func bomAndWhitespaceBeforeBracket() {
        var counter = XtreamJSONCounter()
        counter.feed(Data([0xEF, 0xBB, 0xBF] + Array("  \n\t[{\"a\":1}]".utf8)))
        #expect(counter.objects == 1)
    }
    @Test func bomSplitAcrossChunks() {
        var counter = XtreamJSONCounter()
        counter.feed(Data([0xEF, 0xBB]))
        counter.feed(Data([0xBF] + Array("[{}]".utf8)))
        #expect(counter.objects == 1)
    }
    @Test func threeObjects() { #expect(count(Self.three) == 3) }
    @Test func nestedStructuresDoNotCount() {
        #expect(count(#"[{"a":{"b":{"c":1}},"d":[{"e":2},{"f":3}]}]"#) == 1)
    }
    @Test func bracesInStringsDoNotCount() {
        #expect(count(#"[{"name":"}{ ] [ {"},{"name":"{{{"}]"#) == 2)
    }
    @Test func escapedQuotesAndBackslashes() {
        #expect(count(#"[{"a":"say \"hi\" {"},{"b":"path\\"},{"c":"x"}]"#) == 3)
    }
    @Test func everySplitPosition() {
        let bytes = Array(Self.three.utf8)
        var byteByByte = XtreamJSONCounter()
        for byte in bytes { byteByByte.feed(Data([byte])) }
        #expect(byteByByte.objects == 3)
        for index in 0...bytes.count {
            var counter = XtreamJSONCounter()
            counter.feed(Data(bytes[..<index]))
            counter.feed(Data(bytes[index...]))
            #expect(counter.objects == 3)
        }
    }
    @Test func realEntryShape() {
        let entry = #"{"num":1,"name":"ESPN {HD}","stream_type":"live","stream_id":"7","stream_icon":"","epg_channel_id":null,"category_id":"1"}"#
        #expect(count("[\(entry),\(entry)]") == 2)
    }

    @Test func everySplitPositionOfAHardFixture() {
        let text = #"[{"a":"quote \" brace { bracket [ é","b":"back\\"},{"n":{"x":[{"y":"}]"}],"z":[1,[2,{"k":"]}"}]]},"s":"日本語 {"},{"e":"é\\\"é"}]"#
        let bytes = Array(text.utf8)
        var whole = XtreamJSONCounter()
        whole.feed(Data(bytes))
        #expect(whole.objects == 3)
        for index in 0...bytes.count {
            var counter = XtreamJSONCounter()
            counter.feed(Data(bytes[..<index]))
            counter.feed(Data(bytes[index...]))
            #expect(counter.objects == 3)
        }
    }
}
