import AppKit
import SwiftUI
import VibeCore

/// The Snap Areas tab: the four switches, and a picker for each edge and corner arranged
/// around a picture of the screen.
struct SnapAreasSettingsView: View {
    let model: SnapAreasModel

    private static let pickerWidth: CGFloat = 230
    private static let previewSize = CGSize(width: 220, height: 140)
    @State private var isSystemTilingOn = SystemEdgeTiling.isOn

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            toggles
            if isSystemTilingOn {
                systemTilingNote
            }
            Divider()
            Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                GridRow {
                    picker(.topLeft)
                    picker(.top)
                    picker(.topRight)
                }
                GridRow {
                    picker(.left)
                    ScreenPreview(size: Self.previewSize)
                    picker(.right)
                }
                GridRow {
                    picker(.bottomLeft)
                    picker(.bottom)
                    picker(.bottomRight)
                }
            }
            .disabled(!model.config.isEnabled)
        }
        .padding(20)
        .fixedSize()
        .onAppear { isSystemTilingOn = SystemEdgeTiling.isOn }
        // Coming back from System Settings: the setting may have just been changed there.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isSystemTilingOn = SystemEdgeTiling.isOn
        }
    }

    private var toggles: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 8) {
                toggle("Snap windows by dragging", \.isEnabled) { $0.with(isEnabled: $1) }
                toggle("Restore window size when unsnapped", \.restoresSizeOnUnsnap) {
                    $0.with(restoresSizeOnUnsnap: $1)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                toggle("Haptic feedback", \.hapticFeedback) { $0.with(hapticFeedback: $1) }
                toggle("Animate footprint", \.animatesFootprint) { $0.with(animatesFootprint: $1) }
            }
        }
    }

    private var systemTilingNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.orange)
            Caption(
                "macOS also tiles windows dragged to screen edges or the menu bar, which clashes with snap "
                    + "areas. Turn off both \u{201C}Drag windows to\u{2026}\u{201D} options in Desktop & Dock."
            )
            Button("Open Desktop & Dock…") {
                if let url = SystemEdgeTiling.settingsURL {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
    }

    private func toggle(
        _ title: String,
        _ value: KeyPath<SnapAreaConfig, Bool>,
        set: @escaping (SnapAreaConfig, Bool) -> SnapAreaConfig
    ) -> some View {
        Toggle(title, isOn: Binding(
            get: { model.config[keyPath: value] },
            set: { newValue in model.update { set($0, newValue) } }
        ))
    }

    private func picker(_ zone: SnapZone) -> some View {
        Picker(zone.rawValue, selection: Binding(
            get: { model.config.action(for: zone) },
            set: { action in model.update { $0.setting(zone, to: action) } }
        )) {
            ForEach(SnapZoneAction.options(for: zone), id: \.self) { option in
                Text(option.title).tag(option)
            }
        }
        .labelsHidden()
        .frame(width: Self.pickerWidth)
    }
}

/// The main screen's desktop picture, or a plain gradient if it can't be read.
private struct ScreenPreview: View {
    let size: CGSize
    private static let cornerRadius: CGFloat = 6

    var body: some View {
        Group {
            if let image = Self.desktopPicture() {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: Self.cornerRadius).strokeBorder(.separator))
        .accessibilityHidden(true)
    }

    private static func desktopPicture() -> NSImage? {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        return NSImage(contentsOf: url)
    }
}
