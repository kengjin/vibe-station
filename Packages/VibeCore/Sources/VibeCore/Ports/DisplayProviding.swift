import Foundation

/// Reads the displays that are connected and active right now.
///
/// Implemented by the CoreGraphics adapter in the app; tests use a fake.
public protocol DisplayProviding: Sendable {
    func currentDisplays() -> [DisplayInfo]
}
