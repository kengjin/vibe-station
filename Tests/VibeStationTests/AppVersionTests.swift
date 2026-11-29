import Foundation
import Testing
@testable import VibeStation

@Suite("App version")
struct AppVersionTests {
    @Test("reads the short version from Info.plist values")
    func readsShortVersion() {
        #expect(AppVersion.shortVersion(from: ["CFBundleShortVersionString": "1.2.3"]) == "1.2.3")
    }

    @Test("falls back when the version is missing, blank or not a string")
    func fallsBack() {
        #expect(AppVersion.shortVersion(from: nil) == AppVersion.unknown)
        #expect(AppVersion.shortVersion(from: [:]) == AppVersion.unknown)
        #expect(AppVersion.shortVersion(from: ["CFBundleShortVersionString": "  "]) == AppVersion.unknown)
        #expect(AppVersion.shortVersion(from: ["CFBundleShortVersionString": 3]) == AppVersion.unknown)
    }

    @Test("the running app reports the version project.yml set")
    func currentMatchesBundle() throws {
        let app = try #require(Bundle(identifier: "dev.vibestation.VibeStation"))
        let expected = try #require(app.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        #expect(AppVersion.current == expected)
        #expect(AppVersion.current != AppVersion.unknown)
    }
}
