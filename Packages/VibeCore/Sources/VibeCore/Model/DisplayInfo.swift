import Foundation

/// A display's frame in global screen points.
///
/// VibeCore keeps its own rectangle type so the core stays free of
/// CoreGraphics and its JSON shape stays explicit.
public struct DisplayFrame: Equatable, Hashable, Codable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// One connected display, as reported by the OS adapter.
public struct DisplayInfo: Equatable, Hashable, Codable, Sendable {
    public let vendorID: UInt32
    public let modelID: UInt32
    public let serialNumber: UInt32
    /// `CGDisplayCreateUUIDFromDisplayID`: stable across reboots for the same panel and port.
    public let uuid: String
    public let isBuiltin: Bool
    /// Human-readable name, for labels only. Never part of the identity.
    public let name: String
    public let frame: DisplayFrame

    public init(
        vendorID: UInt32,
        modelID: UInt32,
        serialNumber: UInt32,
        uuid: String,
        isBuiltin: Bool,
        name: String,
        frame: DisplayFrame
    ) {
        self.vendorID = vendorID
        self.modelID = modelID
        self.serialNumber = serialNumber
        self.uuid = uuid
        self.isBuiltin = isBuiltin
        self.name = name
        self.frame = frame
    }

    /// Stable identity of the physical display.
    ///
    /// Uses vendor, model and serial. Many cheap panels and some docks report
    /// serial 0, so those fall back to the display UUID.
    public var key: String {
        let prefix = "\(hex(vendorID))-\(hex(modelID))"
        return serialNumber == 0 ? "\(prefix)-u\(uuid)" : "\(prefix)-s\(hex(serialNumber))"
    }

    private func hex(_ value: UInt32) -> String {
        String(value, radix: 16)
    }
}
