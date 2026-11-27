import Carbon.HIToolbox
import os

/// System-wide keyboard shortcuts, registered with the Carbon hot-key API.
///
/// Menu-bar apps only receive key equivalents while their menu is open, so
/// shortcuts that should work from any app have to be registered here. The
/// Carbon API is event-driven and needs no Accessibility or Input Monitoring
/// permission. Handlers run on the main thread.
@MainActor
final class GlobalHotKeys {
    struct Shortcut: Sendable {
        let keyCode: Int
        let modifiers: Int
    }

    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "GlobalHotKeys")
    /// Four-character signature that tags our hot keys ("VIBE").
    private static let signature: OSType = 0x5649_4245

    private var handlers: [UInt32: @MainActor () -> Void] = [:]
    private var registered: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?

    /// Registers `action` for `shortcut`. Returns false (and logs) if the
    /// shortcut is already taken by another app.
    @discardableResult
    func register(_ shortcut: Shortcut, action: @escaping @MainActor () -> Void) -> Bool {
        guard installHandlerIfNeeded() else { return false }
        let id = UInt32(handlers.count + 1)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode),
            UInt32(shortcut.modifiers),
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else {
            Self.log.error("Couldn't register hot key \(shortcut.keyCode): OSStatus \(status)")
            return false
        }
        registered.append(ref)
        handlers[id] = action
        return true
    }

    /// Unregisters every hot key and the event handler. Safe to call twice; also runs on release.
    func stop() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        handlers = [:]
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
        eventHandler = nil
    }

    isolated deinit {
        stop()
    }

    private func installHandlerIfNeeded() -> Bool {
        if eventHandler != nil {
            return true
        }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
                )
                guard status == noErr, hotKeyID.signature == GlobalHotKeys.signature else { return status }
                let id = hotKeyID.id
                let hotKeys = Unmanaged<GlobalHotKeys>.fromOpaque(userData).takeUnretainedValue()
                // The application event target dispatches on the main thread.
                MainActor.assumeIsolated { hotKeys.handlers[id]?() }
                return noErr
            },
            1,
            &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
        if status != noErr {
            Self.log.error("Couldn't install hot-key handler: OSStatus \(status)")
            return false
        }
        return true
    }
}

extension GlobalHotKeys.Shortcut {
    private static let hyper = controlKey | optionKey | cmdKey

    /// ⌃⌥⌘S. Plain ⌘S would steal Save from every app.
    static let saveLayout = Self(keyCode: kVK_ANSI_S, modifiers: hyper)
    /// ⌃⌥⌘R. Plain ⌘R would steal Reload from every browser.
    static let restoreLayout = Self(keyCode: kVK_ANSI_R, modifiers: hyper)
}
