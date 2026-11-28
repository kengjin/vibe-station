import Testing
@testable import VibeStation

/// Observers register C callbacks pointing at themselves, so they must
/// unregister before they're freed. These release each one after use;
/// a missing teardown would crash here or in a later test.
@MainActor
@Suite("Adapter lifecycle")
struct AdapterLifecycleTests {
    @Test("observers can be started, stopped twice and released")
    func observersTearDown() {
        var display: DisplayChangeObserver? = DisplayChangeObserver { _ in }
        display?.start()
        display?.stop()
        display?.stop()
        display = nil

        var windows: WindowChangeObserver? = WindowChangeObserver {}
        windows?.start()
        windows?.stop()
        windows = nil

        var spaces: SpaceChangeObserver? = SpaceChangeObserver {}
        spaces?.start()
        spaces = nil

        var accessibility: AccessibilityChangeObserver? = AccessibilityChangeObserver {}
        accessibility?.start()
        accessibility = nil
        #expect(display == nil && windows == nil && spaces == nil && accessibility == nil)
    }
}
