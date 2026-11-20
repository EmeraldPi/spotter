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
        let protection = try protect("https://h1.example.invalid/live.ts?token=\(secret)&hd=1000")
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

    @Test func shortUserinfoPasswordAndLoneUserinfoRelyOnBuiltInRedaction() throws {
        let withPassword = try protect("https://abcd:cd@h10.example.invalid/c.ts")
        let line = EngineLog.redacted("GET https://abcd:cd@h10.example.invalid/c.ts")
        #expect(!line.contains(":cd@"))
        withPassword.release()
        let lone = try protect("https://ab@h10.example.invalid/c.ts")
        #expect(!EngineLog.redacted("GET https://ab@h10.example.invalid/c.ts").contains("ab@"))
        lone.release()
    }

    @Test func shortUserWithPasswordIsRefused() {
        guard case .unsupported = PlaybackLogPrivacy.protect(url("https://ab:cd@h10.example.invalid/c.ts")) else {
            Issue.record("a short user beside a password leaks past built-in redaction and must be refused")
            return
        }
    }

    @Test func shortUserWithEmptyPasswordIsRefused() {
        guard case .unsupported = PlaybackLogPrivacy.protect(url("https://ab:@h10.example.invalid/c.ts")) else {
            Issue.record("`ab:@` is not redacted by the engine and must be refused")
            return
        }
    }

    @Test func benignShortQueryValueIsRefusedByDesign() {
        // Deliberately broad fail-closed policy: ?hd=1 is refused like ?username=ab.
        guard case .unsupported = PlaybackLogPrivacy.protect(url("https://h17.example.invalid/c.ts?hd=1")) else {
            Issue.record("short values of unverified query names are refused, credential-like or not")
            return
        }
    }

    @Test(arguments: Array(PlaybackLogPrivacy.verifiedShortQueryNames.sorted()))
    func verifiedShortQueryNamesAreRedactedByTheEngine(name: String) throws {
        let protection = try protect("https://h14.example.invalid/c.ts?\(name)=zq9")
        #expect(!EngineLog.redacted("GET https://h14.example.invalid/c.ts?\(name)=zq9").contains("\(name)=zq9"))
        protection.release()
    }

    @Test(arguments: ["username", "user", "pass", "key", "auth", "u", "p", "sid", "session"])
    func shortQueryValuesOfUnverifiedNamesAreRefused(name: String) {
        guard case .unsupported = PlaybackLogPrivacy.protect(url("https://h15.example.invalid/c.ts?\(name)=zq9")) else {
            Issue.record("short \(name)= value cannot be protected and must be refused")
            return
        }
    }

    @Test func longQueryValuesOfAnyNameAreRegistered() throws {
        let secret = "uname-uniq-6c1d"
        let protection = try protect("https://h16.example.invalid/c.ts?username=\(secret)")
        #expect(!EngineLog.redacted("v \(secret)").contains(secret))
        protection.release()
    }

    @Test func shortXtreamPasswordIsAcceptedButShortUsernameRefused() throws {
        let ok = try protect("http://h11.example.invalid/live/abcd/cd/7.ts")
        #expect(!EngineLog.redacted("GET http://h11.example.invalid/live/abcd/cd/7.ts").contains("/abcd/cd/"))
        ok.release()
        guard case .unsupported = PlaybackLogPrivacy.protect(url("http://h11.example.invalid/live/ab/cdef/7.ts")) else {
            Issue.record("a short Xtream username leaks past built-in redaction and must be refused")
            return
        }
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
