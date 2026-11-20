import AetherEngine
import Foundation
import Testing
@testable import Playback

/// Exercises the real, process-global `EngineLog` secret registry, hence serialized.
@Suite(.serialized)
@MainActor
struct PlaybackLogPrivacyTests {
    private func url(_ s: String) -> URL { URL(string: s)! }

    private struct Unprotectable: Error {}

    private func protect(_ s: String) throws -> PlaybackLogPrivacy.Protection {
        guard case .protected(let protection) = PlaybackLogPrivacy.protect(url(s)) else { throw Unprotectable() }
        return protection
    }

    @Test func queryValueIsRedactedUntilReleased() throws {
        let secret = "q9Zk-uniq-7f3a1"
        let protection = try protect("https://h1.example.invalid/live.ts?token=\(secret)&hd=1")
        #expect(!EngineLog.redacted("fetching ?x=\(secret)").contains(secret))
        protection.release()
        #expect(EngineLog.redacted("fetching ?x=\(secret)").contains(secret))
    }

    @Test func userinfoIsRedacted() throws {
        let user = "usr-uniq-8a2c", pass = "pw-uniq-4d9e"
        let protection = try protect("https://\(user):\(pass)@h2.example.invalid/c.ts")
        let line = EngineLog.redacted("opened \(user) with \(pass)")
        #expect(!line.contains(user) && !line.contains(pass))
        protection.release()
    }

    @Test func encodedNestedURLIsRedacted() throws {
        let inner = "nest-uniq-5b7d"
        let outer = "https://h3.example.invalid/redirect?u=https%3A%2F%2Fh4.example.invalid%2Fstream%2F\(inner)%2Fch.ts"
        let protection = try protect(outer)
        #expect(!EngineLog.redacted("saw \(inner) here").contains(inner))
        protection.release()
    }

    @Test func xtreamPathCredentialsAreRedacted() throws {
        let user = "xu-uniq-1c3e", pass = "xp-uniq-6f8a"
        let protection = try protect("http://h5.example.invalid:8080/live/\(user)/\(pass)/1234.ts")
        let line = EngineLog.redacted("got \(user) and \(pass)")
        #expect(!line.contains(user) && !line.contains(pass))
        protection.release()
    }

    @Test func arbitraryPathTokenIsRedacted() throws {
        let token = "tok-uniq-2e9b4c7d"
        let protection = try protect("https://h6.example.invalid/stream/\(token)/index.m3u8")
        #expect(!EngineLog.redacted("path \(token)").contains(token))
        protection.release()
        #expect(EngineLog.redacted("path \(token)").contains(token))
    }

    @Test func fullURLIsRedacted() throws {
        let full = "https://h7.example.invalid/zz-uniq-3a4b5c/s.ts"
        let protection = try protect(full)
        #expect(!EngineLog.redacted("url=\(full)").contains("zz-uniq-3a4b5c"))
        protection.release()
    }

    @Test func twoOwnersAreReferenceCounted() throws {
        let token = "own-uniq-9d8c7b6a"
        let first = try protect("https://h8.example.invalid/\(token)/a.ts")
        let second = try protect("https://h9.example.invalid/\(token)/b.ts")
        first.release()
        #expect(!EngineLog.redacted("v \(token)").contains(token))
        first.release()  // idempotent: must not unregister the second owner's registration
        #expect(!EngineLog.redacted("v \(token)").contains(token))
        second.release()
        #expect(EngineLog.redacted("v \(token)").contains(token))
    }

    @Test func shortStandardCredentialsRelyOnBuiltInRedaction() throws {
        // <4-byte values cannot be registered; the engine's built-in redaction covers standard shapes.
        let protection = try protect("https://ab:cd@h10.example.invalid/c.ts?username=ab&password=xy9")
        let line = EngineLog.redacted("GET https://ab:cd@h10.example.invalid/c.ts?username=ab&password=xy9")
        #expect(!line.contains("cd@"))
        #expect(!line.contains("password=xy9"))
        protection.release()
        let xtream = try protect("http://h11.example.invalid/live/ab/cd/7.ts")
        #expect(!EngineLog.redacted("GET http://h11.example.invalid/live/ab/cd/7.ts").contains("/ab/cd/"))
        xtream.release()
    }

    @Test func shortArbitraryPathTokenIsRefusedBeforeLoad() throws {
        let result = PlaybackLogPrivacy.protect(url("https://h12.example.invalid/zq/chan.m3u8"))
        guard case .unsupported = result else {
            Issue.record("short arbitrary path token must be refused")
            return
        }
    }

    @Test func benignShortSegmentsAreAccepted() throws {
        for s in ["https://h13.example.invalid/hls/42.m3u8", "https://h13.example.invalid/live/9/12.ts", "https://h13.example.invalid/7"] {
            guard case .protected(let p) = PlaybackLogPrivacy.protect(url(s)) else {
                Issue.record("expected \(s) to be accepted")
                continue
            }
            p.release()
        }
    }
}
