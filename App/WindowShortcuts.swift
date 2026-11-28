import AppKit
import KeyboardShortcuts
import VibeCore

extension KeyboardShortcuts.Name {
    /// ⌃⌥⌘S. Plain ⌘S would steal Save from every app.
    static let saveLayout = Self("saveLayout", initial: .init(.s, modifiers: [.control, .option, .command]))
    /// ⌃⌥⌘R. Plain ⌘R would steal Reload from every browser.
    static let restoreLayout = Self("restoreLayout", initial: .init(.r, modifiers: [.control, .option, .command]))
}

/// The global shortcuts: one per window action, plus save and restore layout.
///
/// Bindings are stored in `UserDefaults` by KeyboardShortcuts under these names, so
/// never rename one. Registration uses the Carbon hot-key API, which needs no
/// Input Monitoring permission.
@MainActor
enum WindowShortcuts {
    private static let controlOption: NSEvent.ModifierFlags = [.control, .option]

    /// Default bindings. Actions not listed start unbound.
    static let defaults: [WindowAction: KeyboardShortcuts.Shortcut] = [
        .leftHalf: .init(.leftArrow, modifiers: controlOption),
        .rightHalf: .init(.rightArrow, modifiers: controlOption),
        .topHalf: .init(.upArrow, modifiers: controlOption),
        .bottomHalf: .init(.downArrow, modifiers: controlOption),
        .topLeft: .init(.u, modifiers: controlOption),
        .topRight: .init(.i, modifiers: controlOption),
        .bottomLeft: .init(.j, modifiers: controlOption),
        .bottomRight: .init(.k, modifiers: controlOption),
        .firstThird: .init(.d, modifiers: controlOption),
        .centerThird: .init(.f, modifiers: controlOption),
        .lastThird: .init(.g, modifiers: controlOption),
        .firstTwoThirds: .init(.e, modifiers: controlOption),
        .lastTwoThirds: .init(.t, modifiers: controlOption),
        .maximize: .init(.return, modifiers: controlOption),
        .maximizeHeight: .init(.upArrow, modifiers: [.control, .option, .shift]),
        .makeSmaller: .init(.minus, modifiers: controlOption),
        .makeLarger: .init(.equal, modifiers: controlOption),
        .center: .init(.c, modifiers: controlOption),
        .restore: .init(.delete, modifiers: controlOption),
        .nextDisplay: .init(.rightArrow, modifiers: [.control, .option, .command]),
        .previousDisplay: .init(.leftArrow, modifiers: [.control, .option, .command]),
    ]

    /// The actions in the order the menu and Settings show them, one array per group.
    static let groups: [[WindowAction]] = [
        [.leftHalf, .rightHalf, .centerHalf, .topHalf, .bottomHalf],
        [.topLeft, .topRight, .bottomLeft, .bottomRight],
        [.firstThird, .centerThird, .lastThird, .firstTwoThirds, .lastTwoThirds],
        [.maximize, .almostMaximize, .maximizeHeight, .makeSmaller, .makeLarger],
        [.center, .restore],
        [.nextDisplay, .previousDisplay],
    ]

    static let names: [WindowAction: KeyboardShortcuts.Name] = Dictionary(
        uniqueKeysWithValues: WindowAction.allCases.map { action in
            (action, KeyboardShortcuts.Name("window_\(action.rawValue)", initial: defaults[action]))
        }
    )

    static func name(for action: WindowAction) -> KeyboardShortcuts.Name {
        names[action] ?? KeyboardShortcuts.Name("window_\(action.rawValue)")
    }

    /// Hooks every shortcut up. Save and restore respect their menu items' disabled
    /// state, so a shortcut does nothing when the menu item would be greyed out.
    static func register(runner: WindowActionRunner, coordinator: AppCoordinator) {
        for action in WindowAction.allCases {
            KeyboardShortcuts.onKeyDown(for: name(for: action)) { [weak runner] in
                runner?.perform(action)
            }
        }
        KeyboardShortcuts.onKeyDown(for: .saveLayout) { [weak coordinator] in
            guard let coordinator, coordinator.canSaveLayout else { return }
            LayoutActions.save(coordinator)
        }
        KeyboardShortcuts.onKeyDown(for: .restoreLayout) { [weak coordinator] in
            guard let coordinator, coordinator.canRestoreLayout else { return }
            LayoutActions.restore(coordinator)
        }
    }

    /// Puts every binding back to its default.
    static func resetAll() {
        KeyboardShortcuts.reset(Array(names.values) + [.saveLayout, .restoreLayout])
    }
}
