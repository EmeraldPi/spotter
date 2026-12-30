import Foundation
import SpotterModels
import Testing
@testable import SpotterTV

@Suite struct TVSourceSummaryTests {
    private func summary(
        _ status: SourceStatus, kind: SourceKind = .xtream, isRefreshing: Bool = false, showsChannels: Bool = true
    ) -> TVSourceSummary {
        TVSourceSummary(kind: kind, status: status, isRefreshing: isRefreshing, showsChannels: showsChannels)
    }

    @Test func channelsAndGuideShareOneLine() throws {
        let content = try #require(summary(SourceStatus(
            channelCount: 2972, programmeCount: 58400, channelsRefreshedAt: .now, guideRefreshedAt: .now)).content)
        #expect(content.hasPrefix("\(2972.formatted()) channels · Guide: \(58400.formatted()) programmes · Updated "))
    }

    @Test func singleCountsAreSingular() throws {
        let content = try #require(summary(SourceStatus(
            channelCount: 1, programmeCount: 1, channelsRefreshedAt: .now, guideRefreshedAt: .now)).content)
        #expect(content.hasPrefix("1 channel · Guide: 1 programme · Updated "))
    }

    @Test func aProblemSharedByChannelsAndGuideShowsOnce() {
        let shared = summary(SourceStatus(channelsProblem: .credentialsMissing, guideProblem: .credentialsMissing))
        #expect(shared.problems == [SourceProblem.credentialsMissing.message])
    }

    @Test func differentProblemsBothShow() {
        let both = summary(SourceStatus(channelsProblem: .unreachable, guideProblem: .guideUnreadable))
        #expect(both.problems == [SourceProblem.unreachable.message, SourceProblem.guideUnreadable.message])
    }

    @Test func expiryAndConnectionsShareOneLineForXtreamOnly() {
        let expires = Date(timeIntervalSince1970: 1_800_000_000)
        let status = SourceStatus(accountExpiresAt: expires, maxConnections: 2)
        let date = expires.formatted(.dateTime.month().day().year())
        #expect(summary(status).account == "Expires \(date) · Up to 2 connections")
        #expect(summary(SourceStatus(maxConnections: 1)).account == "Up to 1 connection")
        #expect(summary(status, kind: .m3u).account == nil)
        #expect(summary(.empty).account == nil)
    }

    @Test func loadingAndMissingContentAreNamed() {
        #expect(summary(.empty).content == "Not loaded yet")
        #expect(summary(.empty, isRefreshing: true).content == "Loading channels…")
        #expect(summary(SourceStatus(channelsProblem: .unreachable, guideProblem: .guideUnavailable)).content == nil)
        #expect(summary(SourceStatus(channelsProblem: .unreachable)).content == "Guide: not loaded yet")
    }

    @Test func aRunningLoadReplacesTheChannelCount() {
        let status = SourceStatus(
            channelCount: 5, programmeCount: 7, channelsRefreshedAt: .now, guideRefreshedAt: .now)
        #expect(summary(status, isRefreshing: true, showsChannels: false).content == "Guide: 7 programmes")
    }
}
