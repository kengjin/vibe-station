import Foundation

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
    public let frame: Rect

    public init(
        vendorID: UInt32,
        modelID: UInt32,
        serialNumber: UInt32,
        uuid: String,
        isBuiltin: Bool,
        name: String,
        frame: Rect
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

    /// `key`, with the UUID of a serial-less display replaced by a wildcard.
    public var looseKey: String {
        Self.looseKey(forKey: key)
    }

    static let uuidMarker = "-u"

    static func looseKey(forKey key: String) -> String {
        guard let range = key.range(of: uuidMarker) else { return key }
        return key[..<range.lowerBound] + uuidMarker + "*"
    }

    private func hex(_ value: UInt32) -> String {
        String(value, radix: 16)
    }
}
