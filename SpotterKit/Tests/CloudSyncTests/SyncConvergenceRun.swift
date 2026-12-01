import Foundation
import SpotterModels
import Testing

@testable import CloudSync

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// One deterministic three-device interleaving: random edits, partial deliveries, restarts and clock jumps
/// (all from a seeded generator, no wall clock), then a full settle that must leave identical documents.
@MainActor
struct SyncConvergenceRun {
    let seed: UInt64
    private static let networks = ["espn", "fox", "abc"]
    private static let leagues = ["nba", "nfl", "mlb"]

    func run() async throws {
        var rng = SplitMix64(seed: seed)
        let cloud = InMemoryCloud(), clock = ClockBox()
        var counter = 0
        func newSource() -> Source {
            counter += 1
            var bytes = [UInt8](repeating: 0, count: 16)
            for i in 0..<16 { bytes[i] = UInt8.random(in: 0...255, using: &rng) }
            return Source(
                id: SourceID(rawValue: UUID(uuid: (
                    bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                    bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))),
                name: "S\(counter)", kind: .m3u, addedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(counter)))
        }

        let ids = [SyncFixtures.devA, SyncFixtures.devB, SyncFixtures.devC]
        var devices = ids.map { SyncTestDevice(cloud: cloud, id: $0, clock: clock, presaveDevice: true) }
        defer { for d in devices { try? FileManager.default.removeItem(at: d.file.deletingLastPathComponent()) } }

        // Some devices start with content of their own.
        for index in devices.indices where Bool.random(using: &rng) {
            devices[index].local.sources.append(newSource())
            devices[index].local.preferences.favoriteTeams = [
                SyncFixtures.team(Self.leagues.randomElement(using: &rng)!, String(Int.random(in: 0..<4, using: &rng)))
            ]
        }
        for index in devices.indices.shuffled(using: &rng) {
            clock.advance(Double(Int.random(in: 0...3, using: &rng)))
            await devices[index].start()
            if Bool.random(using: &rng) { await Self.pump(cloud, devices, only: [index], rng: &rng) }
        }

        for _ in 0..<Int.random(in: 6...14, using: &rng) {
            clock.advance(Double(Int.random(in: 0...120, using: &rng)))
            switch Int.random(in: 0..<10, using: &rng) {
            case 0..<6:
                let index = Int.random(in: 0..<3, using: &rng)
                let source = newSource()
                let draw = Int.random(in: 0..<12, using: &rng)
                let a = Int.random(in: 0..<4, using: &rng), b = Int.random(in: 0..<3, using: &rng)
                let network = Self.networks[b], league = Self.leagues[b]
                let now = clock.date
                await devices[index].edit { snap in
                    let live = snap.sources
                    let pick = live.isEmpty ? nil : live[a % live.count]
                    switch draw {
                    case 0: if !snap.preferences.favoriteTeams.contains(where: { $0.key == SyncFixtures.team(league, String(a)).key }) { snap.preferences.favoriteTeams.append(SyncFixtures.team(league, String(a))) }
                    case 1: if !snap.preferences.favoriteTeams.isEmpty { snap.preferences.favoriteTeams.remove(at: a % snap.preferences.favoriteTeams.count) }
                    case 2:
                        if snap.preferences.hiddenLeagueIDs.contains(league) { snap.preferences.hiddenLeagueIDs.remove(league) }
                        else { snap.preferences.hiddenLeagueIDs.insert(league) }
                    case 3: snap.preferences.appearance = [.system, .dark, .light][b]
                    case 4: snap.sources.append(source)
                    case 5:
                        if let pick {
                            snap.sources.removeAll { $0.id == pick.id }
                            snap.deletedSources = [pick.id]
                        }
                    case 6: if let pick, let i = snap.sources.firstIndex(where: { $0.id == pick.id }) { snap.sources[i].name = "N\(a)\(b)" }
                    case 7: if let pick, let i = snap.sources.firstIndex(where: { $0.id == pick.id }) { snap.sources[i].isEnabled.toggle() }
                    case 8: if let pick { snap.overrides.pin(ChannelID(sourceID: pick.id, key: "c\(a)"), sourceID: pick.id, networkKey: network) }
                    case 9: if let pick { snap.overrides.unpin(networkKey: network, sourceID: pick.id) }
                    case 10:
                        if snap.preferences.favoriteTeams.count > 1 { snap.preferences.favoriteTeams.swapAt(0, snap.preferences.favoriteTeams.count - 1) }
                    default:
                        if let pick { snap.overrides.exclude(ChannelID(sourceID: pick.id, key: "c\(a)"), gameID: "g\(b)", now: now) }
                    }
                }
            case 6, 7:
                cloud.deliverPending()
                let subset = devices.indices.filter { _ in Bool.random(using: &rng) }
                for index in subset { await devices[index].drain() }
            case 8:
                let index = Int.random(in: 0..<3, using: &rng)
                devices[index] = devices[index].restarted()
                await devices[index].start()
            default:
                await Self.pump(cloud, devices, only: Array(devices.indices), rng: &rng)
            }
        }

        // Quiesce: deliver and react until nothing moves.
        await SyncTestDevice.settle(cloud, devices, limit: 80)
        cloud.deliverPending()
        for d in devices { #expect(d.kvs.inner.takeDeliveredChanges().isEmpty, "seed \(seed): not quiescent") }

        let reference = devices[0].engine.documents
        for d in devices.dropFirst() {
            #expect(d.engine.documents == reference, "seed \(seed): documents diverged")
            #expect(d.local.preferences == devices[0].local.preferences, "seed \(seed): preferences diverged")
            #expect(d.local.sources == devices[0].local.sources, "seed \(seed): sources diverged")
            #expect(Set(d.local.overrides.pins) == Set(devices[0].local.overrides.pins), "seed \(seed): pins diverged")
            #expect(
                Set(d.local.overrides.exclusions) == Set(devices[0].local.overrides.exclusions),
                "seed \(seed): exclusions diverged")
        }
        // Every replica holds the very same value under every key: identical bytes AND identical decoded documents.
        for d in devices.dropFirst() {
            #expect(d.prefsDoc != nil && d.prefsDoc == devices[0].prefsDoc, "seed \(seed): preferences document diverged")
            #expect(d.sourcesDoc != nil && d.sourcesDoc == devices[0].sourcesDoc, "seed \(seed): sources document diverged")
            #expect(d.overridesDoc != nil && d.overridesDoc == devices[0].overridesDoc, "seed \(seed): overrides document diverged")
        }
        for key in SyncKeys.all {
            let first = try #require(devices[0].kvs.peek(key), "seed \(seed): cloud empty for \(key)")
            for d in devices.dropFirst() {
                #expect(d.kvs.peek(key) == first, "seed \(seed): KVS bytes diverged for \(key)")
            }
        }
    }

    private static func pump(
        _ cloud: InMemoryCloud, _ devices: [SyncTestDevice], only: [Int], rng: inout SplitMix64
    ) async {
        cloud.deliverPending()
        for index in only { await devices[index].drain() }
    }
}
