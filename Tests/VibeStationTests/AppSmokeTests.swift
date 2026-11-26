import Foundation
import Testing
import VibeCore

@Suite("App smoke")
struct AppSmokeTests {
    @Test("detecting title is the placeholder")
    func initialTitle() {
        #expect(MenuBarStatus.detecting.title == "Detecting…")
    }

    @Test("the app bundle is loaded")
    func bundleIsAvailable() {
        #expect(!Bundle.main.bundlePath.isEmpty)
    }
}
