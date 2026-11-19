import Foundation
import Testing
@testable import SpotterModels

@Suite struct SourceModelsTests {
    @Test func channelIDCombinesSourceAndKey() {
        let sourceID = SourceID.new()
        let id = ChannelID(sourceID: sourceID, key: "espn-1")
        #expect(id.rawValue == "\(sourceID.rawValue.uuidString)/espn-1")
    }

    @Test func sourceProblemMessagesNeverContainURLs() {
        let all: [SourceProblem] = [
            .invalidAddress, .credentialsMissing, .unreachable, .unauthorized,
            .accountExpired(nil), .accountExpired(Date(timeIntervalSince1970: 0)),
            .accountDisabled, .connectionLimit, .notAPlaylist, .empty,
            .guideUnavailable, .guideUnreadable, .storage
        ]
        for problem in all {
            let message = problem.message
            #expect(!message.contains("http") || problem == .invalidAddress)
            if problem != .invalidAddress {
                #expect(!message.contains("@"))
                #expect(!message.contains("/"))
            }
        }
        #expect(SourceProblem.accountExpired(nil).message == "This account has expired.")
    }

    @Test func sourceCodableRoundTrip() throws {
        let source = Source(
            id: SourceID.new(), name: "Provider", kind: .xtream,
            xtreamServer: URL(string: "http://example.com:8080"), xtreamUsername: "user",
            hasGuideOverride: true, isEnabled: true, addedAt: Date(timeIntervalSince1970: 1_000))
        let data = try JSONEncoder().encode(source)
        let json = String(decoding: data, as: UTF8.self)
        #expect(!json.contains("password"))
        #expect(!json.contains("streamURL"))
        #expect(try JSONDecoder().decode(Source.self, from: data) == source)
    }

    @Test func programmeCodableRoundTrip() throws {
        let programme = Programme(
            guideChannelID: "espn.us", start: Date(timeIntervalSince1970: 0),
            stop: Date(timeIntervalSince1970: 3_600), title: "Game", subtitle: nil,
            summary: "Live", categories: ["Sports"])
        let data = try JSONEncoder().encode(programme)
        #expect(try JSONDecoder().decode(Programme.self, from: data) == programme)
    }
}
