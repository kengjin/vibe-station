import Synchronization
import VibeCore

/// Returns a settable list of displays.
final class FakeDisplayProvider: DisplayProviding {
    private let displays: Mutex<[DisplayInfo]>

    init(_ displays: [DisplayInfo]) {
        self.displays = Mutex(displays)
    }

    func set(_ newDisplays: [DisplayInfo]) {
        displays.withLock { $0 = newDisplays }
    }

    func currentDisplays() -> [DisplayInfo] {
        displays.withLock { $0 }
    }
}

enum TestDisplays {
    static let laptop = DisplayInfo(
        vendorID: 1552, modelID: 1, serialNumber: 0, uuid: "LAPTOP-UUID", isBuiltin: true,
        name: "Built-in Display", frame: DisplayFrame(x: 0, y: 0, width: 1512, height: 982)
    )
    static let office = DisplayInfo(
        vendorID: 4268, modelID: 2, serialNumber: 99, uuid: "OFFICE-UUID", isBuiltin: false,
        name: "Office Monitor", frame: DisplayFrame(x: 1512, y: 0, width: 2560, height: 1440)
    )
}
