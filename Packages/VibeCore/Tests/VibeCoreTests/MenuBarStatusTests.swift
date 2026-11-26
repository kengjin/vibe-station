import Testing
import VibeCore

@Suite("MenuBarStatus")
struct MenuBarStatusTests {
    @Test("initial status has no location and shows the placeholder title")
    func initialHasNoLocation() {
        #expect(MenuBarStatus.initial.locationName == nil)
        #expect(MenuBarStatus.initial.hasLocation == false)
        #expect(MenuBarStatus.initial.title == "No location")
    }

    @Test("a named location is shown as its name")
    func namedLocationTitle() {
        let status = MenuBarStatus(locationName: "Studio")
        #expect(status.hasLocation)
        #expect(status.title == "Studio")
    }

    @Test("a whitespace-only name counts as no location")
    func whitespaceOnlyNameIsNoLocation() {
        let status = MenuBarStatus(locationName: "   \n\t ")
        #expect(status.hasLocation == false)
        #expect(status.title == "No location")
    }

    @Test("the name is trimmed before display")
    func nameIsTrimmed() {
        #expect(MenuBarStatus(locationName: "  Desk  ").title == "Desk")
    }

    @Test("version is non-empty")
    func versionIsNonEmpty() {
        #expect(!VibeCore.version.isEmpty)
        #expect(VibeCore.appName == "Vibe Station")
    }
}
