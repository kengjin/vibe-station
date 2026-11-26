import Foundation
import Testing
import VibeCore

@Suite("App smoke")
struct AppSmokeTests {
    @Test("initial menu bar title is the placeholder")
    func initialTitle() {
        #expect(MenuBarStatus.initial.title == "No location")
    }

    @Test("the app bundle is loaded")
    func bundleIsAvailable() {
        #expect(!Bundle.main.bundlePath.isEmpty)
    }
}
