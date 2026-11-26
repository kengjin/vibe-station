import VibeCore

/// Reads the windows of every app that owns normal windows, through the Accessibility API.
///
/// Apps come from `WindowOwningApps` (window owners, looked up by real process
/// ID), so menu-bar apps with real windows are included. Their popovers and
/// panels are dropped later by `LayoutFilter`, which keeps only `AXStandardWindow`s.
struct AXWindowProvider: WindowProviding {
    func snapshot() throws(WindowReadError) -> [WindowSnapshot] {
        try AXWindowReader.readAll().map(\.snapshot)
    }
}
