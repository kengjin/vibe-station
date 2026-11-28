import ApplicationServices
import CoreGraphics
import Foundation

/// A failed Accessibility attribute read, carrying the AX error code.
struct AXReadFailure: Error, Equatable {
    let code: AXError
}

/// Small typed readers over `AXUIElementCopyAttributeValue`.
extension AXUIElement {
    /// Reads a raw attribute value. Throws the AX error if the read fails.
    func value(_ attribute: String) throws(AXReadFailure) -> CFTypeRef {
        var result: CFTypeRef?
        let code = AXUIElementCopyAttributeValue(self, attribute as CFString, &result)
        guard code == .success, let result else {
            throw AXReadFailure(code: code == .success ? .noValue : code)
        }
        return result
    }

    func string(_ attribute: String) -> String? {
        guard let value = try? value(attribute), CFGetTypeID(value) == CFStringGetTypeID() else { return nil }
        return value as? String
    }

    func bool(_ attribute: String) -> Bool? {
        guard let value = try? value(attribute), CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return value as? Bool
    }

    func point(_ attribute: String) -> CGPoint? {
        var point = CGPoint.zero
        guard let value = axValue(attribute, type: .cgPoint),
              AXValueGetValue(value, .cgPoint, &point) else { return nil }
        return point
    }

    func size(_ attribute: String) -> CGSize? {
        var size = CGSize.zero
        guard let value = axValue(attribute, type: .cgSize),
              AXValueGetValue(value, .cgSize, &size) else { return nil }
        return size
    }

    /// Reads a single element, e.g. the focused window.
    func element(_ attribute: String) -> AXUIElement? {
        guard let raw = try? value(attribute), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(raw, to: AXUIElement.self)
    }

    /// Whether the attribute can be written, e.g. whether a window can be resized.
    func isSettable(_ attribute: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, attribute as CFString, &settable) == .success && settable.boolValue
    }

    /// Reads an array of elements, e.g. an app's windows.
    func elements(_ attribute: String) throws(AXReadFailure) -> [AXUIElement] {
        let raw = try value(attribute)
        guard CFGetTypeID(raw) == CFArrayGetTypeID(), let array = raw as? [CFTypeRef] else {
            throw AXReadFailure(code: .illegalArgument)
        }
        return array.filter { CFGetTypeID($0) == AXUIElementGetTypeID() }
            .map { unsafeDowncast($0, to: AXUIElement.self) }
    }

    /// Writes a position. Returns the AX error code (`.success` on success).
    func set(_ attribute: String, point: CGPoint) -> AXError {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return .cannotComplete }
        return AXUIElementSetAttributeValue(self, attribute as CFString, value)
    }

    /// Writes a size. Returns the AX error code (`.success` on success).
    func set(_ attribute: String, size: CGSize) -> AXError {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return .cannotComplete }
        return AXUIElementSetAttributeValue(self, attribute as CFString, value)
    }

    /// Writes a boolean. Returns the AX error code (`.success` on success).
    func set(_ attribute: String, bool: Bool) -> AXError {
        AXUIElementSetAttributeValue(self, attribute as CFString, bool as CFBoolean)
    }

    private func axValue(_ attribute: String, type: AXValueType) -> AXValue? {
        guard let raw = try? value(attribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        let value = unsafeDowncast(raw, to: AXValue.self)
        return AXValueGetType(value) == type ? value : nil
    }
}
