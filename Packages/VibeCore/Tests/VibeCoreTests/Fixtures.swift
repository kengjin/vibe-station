import Foundation
import VibeCore

/// Shared display and location fixtures for VibeCore tests.
enum Fixtures {
    static let builtin = DisplayInfo(
        vendorID: 0x610,
        modelID: 0xA050,
        serialNumber: 0xFD62_6D62,
        uuid: "37D8832A-2D66-02CA-B9F7-8F30A301B230",
        isBuiltin: true,
        name: "Built-in Retina Display",
        frame: DisplayFrame(x: 0, y: 0, width: 1440, height: 932)
    )

    static let dell = DisplayInfo(
        vendorID: 0x10AC,
        modelID: 0x42AB,
        serialNumber: 0x4C33_3132,
        uuid: "A1B2C3D4-0000-1111-2222-333344445555",
        isBuiltin: false,
        name: "DELL U4025QW",
        frame: DisplayFrame(x: 1440, y: -500, width: 5120, height: 2160)
    )

    /// A cheap panel that reports serial 0, so its key falls back to the UUID.
    static func noSerialPanel(uuid: String, x: Double) -> DisplayInfo {
        DisplayInfo(
            vendorID: 0x22F0,
            modelID: 0x0101,
            serialNumber: 0,
            uuid: uuid,
            isBuiltin: false,
            name: "Generic Panel",
            frame: DisplayFrame(x: x, y: 0, width: 1920, height: 1080)
        )
    }

    static let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

    static func location(
        _ name: String,
        displays: [DisplayInfo],
        id: UUID = UUID()
    ) throws -> Location {
        try Location.make(
            id: id,
            name: name,
            fingerprint: LocationFingerprint(displays: displays),
            createdAt: fixedDate
        )
    }
}
