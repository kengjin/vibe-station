import KeyboardShortcuts
import SwiftUI
import VibeCore

/// The Shortcuts tab: a recorder for every window action, plus save and restore layout.
struct ShortcutsSettingsView: View {
    /// Halves, quarters and thirds on the left; the rest on the right.
    private static let leftGroupCount = 3
    private static let leftColumn = Array(WindowShortcuts.groups.prefix(leftGroupCount))
    private static let rightColumn = Array(WindowShortcuts.groups.dropFirst(leftGroupCount))
    private static let groupSpacing: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 32) {
                column(Self.leftColumn)
                column(Self.rightColumn, extraGroup: layoutRows)
            }
            Divider()
            HStack {
                Caption(
                    "Shortcuts work in every app. If another app already uses a combination, "
                        + "recording it shows a warning."
                )
                Spacer()
                Button("Restore Defaults") { WindowShortcuts.resetAll() }
            }
        }
        .padding(20)
        .fixedSize()
    }

    /// One grid per column, so labels, glyphs and recorders line up in every group.
    private func column(
        _ groups: [[WindowAction]],
        extraGroup: (some View)? = EmptyView?.none
    ) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 6) {
            ForEach(groups.indices, id: \.self) { index in
                if index > 0 {
                    groupGap
                }
                ForEach(groups[index], id: \.self) { action in
                    row(action.title, glyph: ActionGlyph(action: action), name: WindowShortcuts.name(for: action))
                }
            }
            if let extraGroup {
                groupGap
                extraGroup
            }
        }
    }

    @ViewBuilder
    private var layoutRows: some View {
        row("Save Layout", glyph: LayoutGlyph(systemName: "square.and.arrow.down"), name: .saveLayout)
        row("Restore Layout", glyph: LayoutGlyph(systemName: "rectangle.3.group"), name: .restoreLayout)
    }

    private var groupGap: some View {
        GridRow { Color.clear.frame(width: 0, height: Self.groupSpacing - 6) }
    }

    private func row(_ title: String, glyph: some View, name: KeyboardShortcuts.Name) -> some View {
        GridRow {
            Text(title)
            glyph
            recorder(name)
        }
    }

    /// The package's recorder is a search field whose capsule border almost disappears on a
    /// plain window background, so a visible border is drawn around it. It keeps its own
    /// size (it won't stretch), so the border is sized to the field, not to a fixed width.
    private func recorder(_ name: KeyboardShortcuts.Name) -> some View {
        KeyboardShortcuts.Recorder(for: name)
            .fixedSize()
            .overlay(Capsule().strokeBorder(.separator))
    }
}

/// An SF Symbol sized and coloured like `ActionGlyph`, for rows that aren't window actions.
private struct LayoutGlyph: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .frame(width: ActionGlyph.size.width, height: ActionGlyph.size.height)
            .accessibilityHidden(true)
    }
}
