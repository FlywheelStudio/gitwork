import Foundation
import Testing
@testable import GitworkCore

@Suite struct UpdatePolicyTests {
    let feed = "https://github.com/FlywheelStudio/gitwork/releases/download/mac-appcast/appcast.xml"
    let key = Data(repeating: 7, count: 32).base64EncodedString()

    @Test func aBuildWithAFeedAndARealKeyHasAnUpdater() {
        #expect(UpdatePolicy.isConfigured(feedURL: feed, publicKey: key))
    }

    @Test func aDevelopmentBuildHasNoUpdater() {
        #expect(!UpdatePolicy.isConfigured(feedURL: feed, publicKey: ""))
        #expect(!UpdatePolicy.isConfigured(feedURL: feed, publicKey: nil))
        #expect(!UpdatePolicy.isConfigured(feedURL: feed, publicKey: "__SPARKLE_PUBLIC_KEY__"))
        // Not an Ed25519 public key: wrong length, or not base64.
        #expect(!UpdatePolicy.isConfigured(feedURL: feed, publicKey: Data(count: 16).base64EncodedString()))
        #expect(!UpdatePolicy.isConfigured(feedURL: feed, publicKey: "not base64!"))
        #expect(!UpdatePolicy.isConfigured(feedURL: nil, publicKey: key))
        #expect(!UpdatePolicy.isConfigured(feedURL: "file:///tmp/appcast.xml", publicKey: key))
    }

    @Test func checksAtMostOnceADay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(UpdatePolicy.shouldCheck(enabled: true, lastCheck: nil, now: now))
        #expect(!UpdatePolicy.shouldCheck(enabled: true, lastCheck: now.addingTimeInterval(-3600), now: now))
        #expect(UpdatePolicy.shouldCheck(enabled: true, lastCheck: now.addingTimeInterval(-UpdatePolicy.interval), now: now))
        // A clock that moved backwards must not block checks for good.
        #expect(UpdatePolicy.shouldCheck(enabled: true, lastCheck: now.addingTimeInterval(86_400 * 30), now: now))
    }

    @Test func theSwitchTurnsChecksOff() {
        #expect(!UpdatePolicy.shouldCheck(enabled: false, lastCheck: nil))
    }
}
