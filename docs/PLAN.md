# Vibe Station: Implementation Plan

A lightweight macOS menu bar app for Apple silicon. It recognises which set of monitors is connected (a **location**), remembers the window layout for that location, and puts windows back where they were when you reconnect.

## Decisions

| Topic | Decision |
|---|---|
| Language / UI | Swift 6, AppKit + SwiftUI `MenuBarExtra`. No Dock icon (`LSUIElement`). |
| Minimum OS | macOS 15 Sequoia, arm64 only |
| Location identity | The exact set of connected displays, built-in screen included |
| Saving | Auto-save in the background, plus a manual "Save layout now" |
| Restore | Move open windows, and launch apps from the layout that aren't running |
| Multi-window apps | Match on window title first, then fall back to window order |
| Distribution | Personal use, signed with your own Apple Development certificate |
| v1 extras | Launch at login, list of excluded apps, Spaces (experimental), export/import |
| Window management | Keyboard shortcuts and drag-to-snap areas for the focused window (phases 9–10); shortcuts via the `KeyboardShortcuts` package |

---

## Architecture

```
┌──────────────────────────── VibeStation.app ────────────────────────────┐
│  UI (SwiftUI MenuBarExtra + Settings window)                            │
│        │                                                                │
│  AppCoordinator (@MainActor, @Observable): state machine below          │
│        │                                                                │
│  ┌─────┴────────┬──────────────┬───────────────┬──────────────────┐     │
│  DisplayMonitor  WindowObserver  LayoutRestorer  SpacesBridge (exp.)│     │
│  (CGDisplay*)    (AXObserver)    (AX set frame)  (private CGS APIs) │     │
│        └─────────────┴───────┬───────┴─────────────────┘            │     │
│                     VibeCore (pure Swift package, no AppKit)        │     │
│   Fingerprint · Layout model · WindowMatcher · Geometry · Store     │     │
└──────────────────────────────────────────────────────────────────────────┘
```

**VibeCore** is a Swift package of plain logic: models, matching, coordinate maths and persistence. It talks to the OS only through protocols (`DisplayProviding`, `WindowProviding`, `AppLaunching`), so it can be unit-tested with fakes, which is where most of the 80% coverage comes from.
The **Mac adapters** implement those protocols on top of the real APIs and stay thin.

### Repo layout
```
vibe-station/
├── .gitignore  .gitattributes  .editorconfig  .swiftformat  .swiftlint.yml  Brewfile  CLAUDE.md
├── Config/                     # Signing.xcconfig, Local.xcconfig.example (Local.xcconfig is gitignored)
├── scripts/                    # bootstrap.sh, hooks/pre-commit
├── project.yml                 # XcodeGen spec (diffable; .xcodeproj is generated and gitignored)
├── App/                        # @main, MenuBarExtra, Settings views, Info.plist, entitlements
├── Packages/VibeCore/
│   ├── Sources/VibeCore/
│   │   ├── Model/              # Location, DisplayFingerprint, WindowRecord, Layout
│   │   ├── Matching/           # WindowMatcher (title → order fallback)
│   │   ├── Geometry/           # AX⇄Cocoa coordinate conversion, relative frames
│   │   ├── Store/              # LocationStore (JSON, atomic writes, schema version)
│   │   └── Ports/              # protocols for display/window/launch/spaces
│   └── Tests/VibeCoreTests/    # Swift Testing
├── Sources/MacAdapters/        # AXWindowProvider, CGDisplayProvider, NSWorkspaceLauncher, SpacesBridge
├── docs/PLAN.md
└── docs/TESTING.md             # manual checklist, one section per phase
```

---

## Core concepts

### 1. Telling locations apart (display fingerprint)
For each online display (`CGGetOnlineDisplayList`), record:
- `CGDisplayVendorNumber`, `CGDisplayModelNumber`, `CGDisplaySerialNumber`
- `CGDisplayCreateUUIDFromDisplayID` (stable across reboots for the same panel and port)
- `CGDisplayIsBuiltin`, the native pixel size, and `NSScreen.localizedName` (used for labels only)

**Location fingerprint** = the set of per-display keys `vendor:model:serial`, sorted and hashed.
- If a monitor reports serial `0` (common on cheap panels and some docks), use the display UUID instead.
- Matching is exact first, then a fuzzy step: two identical monitors with serial 0 are told apart by their arrangement (relative position).
- A lid-closed (clamshell) setup is its own location, because the built-in screen isn't in the set.

### 2. What gets saved
```swift
struct Location: Codable, Identifiable {
  let id: UUID
  var name: String                // "Office", "Home desk"
  let fingerprint: LocationFingerprint
  var layout: Layout              // last auto-saved layout
  var pinnedLayout: Layout?       // from "Save layout now"; used in preference when set
  var updatedAt: Date
}
struct WindowRecord: Codable {
  let bundleID: String
  let appPath: URL                // used to relaunch the app
  let title: String
  let indexInApp: Int             // z-order index within the app, for fallback matching
  let displayKey: String          // which display it was on
  let frameInDisplay: CGRect      // absolute points, relative to that display's origin
  let relativeFrame: CGRect       // 0...1 fractions, used if the display's resolution changed
  let isMinimized: Bool
  let spaceIndex: Int?            // experimental
}
```
Saved in `~/Library/Application Support/VibeStation/locations.json`. Writes are atomic (temp file + rename), the file has a `schemaVersion`, and the previous file is kept as a `.bak`. Export/import uses the same JSON.

### 3. App states (the key to auto-save working)
```
        displays change (begin flag)
 STABLE ───────────────────────────► RECONFIGURING ── settle 1.5 s ──► IDENTIFYING
   ▲  auto-save ON                    auto-save FROZEN                    │
   │                                                     known location? ─┤
   │◄──── RESTORING (auto-save frozen) ◄──── yes ─────────────────────────┤
   │                                                                      │ no
   └──────────── NEW LOCATION (prompt in menu bar to name it) ◄───────────┘
```
**The main pitfall:** when you unplug a monitor, macOS moves all its windows onto the laptop screen before you can react. A naive auto-save would then overwrite your good layout with that pile of windows. So:
- `CGDisplayRegisterReconfigurationCallback` fires with `kCGDisplayBeginConfigurationFlag` *before* the change happens. At that moment we freeze auto-save immediately and keep the last good layout.
- Auto-save only runs in `STABLE`, and is debounced (2 s after the last move or resize).
- Display events come in bursts, so everything is debounced into one "settled" event.

### 4. Watching windows (auto-save)
- `NSWorkspace` notifications for app launch and quit → attach or detach an `AXObserver` per app.
- AX notifications: `kAXWindowCreated`, `kAXWindowMoved`, `kAXWindowResized`, `kAXUIElementDestroyed`, `kAXWindowMiniaturized`.
- A snapshot reads each window's `kAXPosition`, `kAXSize`, `kAXTitle`, `kAXMinimized`, `kAXSubrole` (only `AXStandardWindow` is kept) and `AXFullScreen` (full-screen windows are skipped).
- Ignored: excluded apps, background-only apps, sheets, panels, popovers and windows smaller than 50×50. Menu-bar apps (`LSUIElement`) are included, because some have real windows (e.g. Device Hub); only their `AXStandardWindow`s are kept.

### 5. Restore
1. Pick `pinnedLayout ?? layout` for the location.
2. For each app in the layout that isn't running and isn't excluded, call `NSWorkspace.openApplication(at:configuration:)` with `activates = false`. Wait for its windows (via `kAXWindowCreated`, timeout 10 s per app). Apps are launched in parallel with a concurrency limit of 4.
3. **Match windows** with `WindowMatcher`:
   1. same bundle ID, exact title → assign
   2. same bundle ID, title similarity (normalised; e.g. `"PLAN.md — vibe-station"` still matches after the file name changes) → assign
   3. left-over windows → by `indexInApp` order
   4. extra live windows are left alone
4. **Apply frames** with the AX workaround of setting **size → position → size**, because macOS clamps a window's size to the display it's currently on.
5. Do a second pass after 500 ms to fix apps that animate or snap back (Electron and some Java apps do).
6. Convert coordinates: AX uses a top-left origin on the primary display and Cocoa uses bottom-left, so `Geometry` converts once in one place (unit-tested). If a display's resolution changed, use `relativeFrame`.
7. Show a menu bar summary such as "Restored 14 windows · 2 apps launched · 1 not found".

Optional global hotkey to re-apply the layout: not in v1, but cheap to add later.

### 6. Menu bar UI
```
[▣ Office]                         ← icon + location name in the menu bar
 ─────────────────────────
 📍 Office  (3 displays)    Rename…
 Save layout now            ⌃⌥⌘S
 Restore layout             ⌃⌥⌘R
 Auto-save                  ✓
 ─────────────────────────
 Locations ▸  Office · Home desk · Laptop only   (switch, rename, delete, forget)
 Excluded apps…
 Export layouts… / Import layouts…
 ─────────────────────────
 Settings…  (launch at login, show name in menu bar, Spaces [experimental], restore delay)
 Quit
```
When it sees an unknown set of monitors, the menu bar shows `▣ New location` and a "Name this location…" field. Naming it saves the current layout.

### 7. Permissions and signing
- **Accessibility** is required. On first launch, ask with `AXIsProcessTrustedWithOptions` and show an onboarding window that links to System Settings ▸ Privacy & Security ▸ Accessibility, and detects when access is granted.
- Not needed: Screen Recording (titles come from AX, not `CGWindowList`).
- **No App Sandbox.** The sandbox blocks controlling other apps.
- **Signing gotcha:** macOS ties the Accessibility grant to the code signature. Ad-hoc signed debug builds lose the permission on *every rebuild*. Sign with a fixed Apple Development certificate (a free Apple ID works) so the grant persists.
- Launch at login uses `SMAppService.mainApp.register()`.

### 8. Spaces (experimental, behind a toggle)
Be clear-eyed about this one:
- **Reading** which Space a window is on works through private SkyLight/CGS APIs (`CGSCopySpacesForWindows`, `CGSCopyManagedDisplaySpaces`) and a window ID from `_AXUIElementGetWindow`.
- **Moving** a window to another Space with `CGSMoveWindowsToManagedSpace` has been **blocked for normal apps since macOS 14.5 / Sequoia**. Tools like yabai only manage it with SIP partly disabled, which this plan won't require.
- v1 approach: record `spaceIndex`. On restore, if a window is on the wrong Space, use a best-effort fallback: simulate a drag of the window while switching Spaces (`Ctrl+→`). This needs the Mission Control shortcuts enabled. If it fails, leave the window where it is and report it.
- Everything private sits behind the `SpacesBridge` protocol, so if an OS update breaks it, only that feature turns off.

---

## Delivery phases

Each phase ends with something working. Work is test-first (Swift Testing) for VibeCore, and adapters are checked by hand against a written checklist.

| # | Phase | Delivers | Done when | Model |
|---|---|---|---|---|
| H | **Repo hygiene** | See [Phase H](#phase-h-repo-hygiene) below: Swift/Xcode `.gitignore`, `.gitattributes`, `.editorconfig`, SwiftFormat + SwiftLint configs, git-ignored local signing config, pre-commit hook, `CLAUDE.md`, README | `git status` stays clean after a build; lint and format hooks run on commit; no signing team ID or secrets tracked | Haiku · Opus reviews |
| 0 | **Scaffold** | XcodeGen project, VibeCore package, menu bar item, signing, CI build (`xcodebuild` + `swift test`) | An empty menu bar app launches with no Dock icon | Haiku |
| 1 | **Displays** | `CGDisplayProvider`, fingerprint, reconfiguration callback, debounced state machine | Plugging or unplugging a monitor shows the right "Location X / New location" within 2 s | Opus: state machine · Sonnet: adapter |
| 2 | **Read windows** | Accessibility onboarding, `AXWindowProvider` snapshot, Geometry conversion | "Save layout now" writes correct JSON for every standard window | Sonnet |
| 3 | **Restore (running apps)** | WindowMatcher, size→position→size apply, second pass | Mess windows up → "Restore" puts them back within ±2 pt | Sonnet · Opus reviews matcher |
| 4 | **Auto** | AXObserver auto-save, freeze while reconfiguring, auto-restore on connect, launch of missing apps | Unplug → replug restores the layout with no clicks, and the layout isn't overwritten by the pile-up on the laptop screen | Opus |
| 5 | **Naming & management** | Rename, location list, delete, pinned vs auto layout, restore summary | Name shows in the menu bar; can manage 3+ locations | Sonnet |
| 6 | **Extras** | Launch at login, excluded apps, export/import, settings window | All four work and survive a restart | Haiku: export/import, login item · Sonnet: settings UI |
| 7 | **Spaces (exp.)** | SpacesBridge read + best-effort move, toggle off by default | Windows on Space 2 go back to Space 2, or are reported as not moved | Opus |
| 8 | **Hardening** | Sleep/wake, clamshell, docks with daisy-chained monitors, identical monitors, apps that ignore AX | Edge-case checklist passes; memory under 30 MB after 24 h | Sonnet · Opus final review |
| 9 | **Window shortcuts** | `WindowAction` + `SnapCalculator` in VibeCore, focused-window adapter, KeyboardShortcuts recorder, Settings tabs, repeat-press cycling | Every action in [Phase 9](#phase-9-window-shortcuts) moves the focused window within ±2 pt on two displays; shortcuts can be rebound and cleared and survive a restart | Sonnet: calculator, adapter, UI · Opus: cycling and history |
| 10 | **Snap areas** | Drag-to-snap with 8 configurable zones, footprint overlay, restore size when unsnapped, haptics | Dragging to each zone shows the footprint and snaps on release; unsnapping restores the old size; idle CPU stays at 0% | Opus: drag state machine · Sonnet: overlay, settings tab |

### Phase H: repo hygiene
This runs before any app code, so the first real commit already has clean tooling.

1. **Replace `.gitignore`.** The current one is the GitHub Rust template (`target/`, `*.rs.bk`) and fits nothing here. Use one for Swift, Xcode and macOS:
   ```gitignore
   # macOS
   .DS_Store
   # Xcode (project is generated by XcodeGen)
   *.xcodeproj/
   *.xcworkspace/
   xcuserdata/
   DerivedData/
   build/
   *.xcresult
   *.ipa
   *.dSYM.zip
   *.dSYM
   # SwiftPM
   .build/
   .swiftpm/
   Packages/*/.build/
   # Local signing and secrets (never commit)
   Config/Local.xcconfig
   *.p12
   *.mobileprovision
   .env*
   # Coverage and tooling
   *.profdata
   *.lcov
   coverage/
   # Editors
   .vscode/
   .idea/
   ```
   Keep `Package.resolved` tracked so dependency versions are pinned.
2. **`.gitattributes`:** `* text=auto eol=lf`, `*.pbxproj merge=union`, and `*.png *.icns binary`.
3. **`.editorconfig`:** 4-space indent, LF line endings, UTF-8, trim trailing whitespace, final newline.
4. **Formatting and linting:** `.swiftformat` (Swift 6, 120 columns) and `.swiftlint.yml` (on by default: `force_unwrapping` and `force_try`; file length warns at 400 lines and errors at 800; function body length 50 lines, matching the coding rules). Install with `brew install swiftformat swiftlint xcodegen`, and check the versions in a `Brewfile`.
5. **Local signing config:** commit `Config/Signing.xcconfig`, which includes the optional file `#include? "Local.xcconfig"`, and commit `Config/Local.xcconfig.example` with `DEVELOPMENT_TEAM = YOUR_TEAM_ID`. The real `Local.xcconfig` is ignored, so your team ID never lands in the repo, and `project.yml` reads from it.
6. **Pre-commit hook** (`scripts/hooks/pre-commit`, installed by `scripts/bootstrap.sh` running `git config core.hooksPath scripts/hooks`):
   - `swiftformat --lint` and `swiftlint` on staged Swift files (errors block the commit; warnings are shown but don't)
   - a secrets scan with `gitleaks protect --staged` (skipped with a warning if gitleaks isn't installed)
   - block files over 5 MB
7. **`scripts/bootstrap.sh`:** one command for a fresh clone. It runs `brew bundle`, installs the hooks, copies `Local.xcconfig.example` to `Local.xcconfig` if missing, and runs `xcodegen generate`.
8. **`CLAUDE.md`:** project conventions for agent sessions: the build and test commands, the phase loop, the model-routing table, "VibeCore must not import AppKit", and the commit format.
9. **README:** what the app does, requirements (macOS 15, Apple silicon, Accessibility permission), `./scripts/bootstrap.sh`, and build/test commands.

**Test for Phase H:** on a fresh clone run `bootstrap.sh`, then `git status` must be clean. Stage a file that breaks a lint rule and check that the commit is blocked. Stage a fake `AKIA…` key and check that gitleaks blocks it. Then commit with `chore: repo hygiene and tooling` and push to `main`.

## Window management (phases 9–10)

Vibe Station already moves windows for restores. Phases 9 and 10 let you move the **focused window** by hand: with a keyboard shortcut, or by dragging it to a screen edge or corner. The aim is to replace a separate window-snapping utility, so the defaults match the familiar ⌃⌥ layout and the drag zones match common expectations. Icons, names and the settings layout are our own.

Decisions taken:
- **Scope:** every action below, including thirds and repeat-press cycling.
- **Defaults:** shortcuts are bound out of the box (table below). If another app already holds a combo, registration fails and the recorder shows it as unavailable; quit the other utility after switching.
- **Recorder and registration:** the [`KeyboardShortcuts`](https://github.com/sindresorhus/KeyboardShortcuts) Swift package (MIT). It gives a recorder view, `UserDefaults` storage, conflict warnings and Carbon registration (no Input Monitoring permission). It replaces `GlobalHotKeys.swift`, and Save/Restore layout move onto it too, so they become rebindable. Pin an exact release in `project.yml` and keep `Package.resolved` tracked. It is used only by the app target, never by VibeCore.

### Shared building blocks (VibeCore, pure Swift)
| Piece | What it does |
|---|---|
| `Model/WindowAction.swift` | Enum of every action: halves (left, right, top, bottom, center), quarters, thirds (first, center, last, first two, last two), maximize, almost maximize, maximize height, smaller, larger, center, restore, next display, previous display. `Codable` with stable raw values for settings. |
| `Geometry/SnapCalculator.swift` | `target(for:window:screen:screens:cycle:) -> Rect?`. Takes the window frame and the screen's **visible** frame (menu bar and Dock excluded), both in AX top-left coordinates, and returns the new frame. All tuning lives in a `SnapMetrics` value: almost-maximize 90%, resize step 30 pt, minimum size 200×150 pt, gap 0. |
| `Geometry/SnapCycle.swift` | Repeat-press cycling. If the same action hits the same window again and the window still has the frame we gave it (±2 pt), step the fraction **½ → ⅔ → ⅓ → ½**. Applies to the four halves and the four quarters (width only). Any other action, window or a manual move resets it. |
| `Matching/FrameHistory.swift` | Immutable, bounded (100 windows, oldest dropped) map of window ID → pre-action frame and last snapped frame. Feeds **Restore** (⌃⌥⌫) and phase 10's "restore size when unsnapped". |
| Display order | Next/previous display orders screens left→right, then top→bottom, keeps the window's position relative to the screen (reusing `LayoutGeometry`), and clamps it to fit. Wraps around. |

Behaviour rules the tests pin down:
- Make smaller/larger keep any edge that touches a screen edge anchored, and stop at the minimum size or the visible frame.
- Center and next/previous display only move; every other action also resizes. A non-resizable window is moved to the target's origin (centred in the target for center actions).
- Apps with a minimum size can end up larger than asked. After applying, read the frame back; for right- and bottom-anchored targets, shift the window so its far edge lands on the screen edge.

### Phase 9: window shortcuts
**New port and adapters**
- `Ports/FocusedWindowControlling.swift`: `focusedWindow() throws(WindowReadError) -> FocusedWindow?` (window ID, bundle ID, frame, isResizable) and `setFrame(_:for:) -> MoveOutcome`. Blocking, so callers run it off the main actor.
- `Ports/ScreenAreaProviding.swift`: `[ScreenArea]` with `frame` and `visibleFrame` in AX coordinates. Kept apart from `DisplayInfo`, which is part of stored location data.
- `MacAdapters/AXFocusedWindowController.swift`: reads `kAXFocusedApplicationAttribute` → `kAXFocusedWindowAttribute` from the system-wide element, gets the window ID with `_AXUIElementGetWindow` (already looked up in `PrivateSpacesAPI`), and sets the frame with the size → position → size pass from `AXRestoreSession` (move that helper into a shared file rather than copying it), including the `AXEnhancedUserInterface` toggle.
- `MacAdapters/NSScreenAreaProvider.swift`: `NSScreen.screens` converted to AX coordinates.

**App**
- `App/WindowShortcuts.swift`: one `KeyboardShortcuts.Name` per action, with the defaults below; save/restore layout names too. `GlobalHotKeys.swift` is deleted.
- `App/WindowActionRunner.swift` (`@MainActor`): shortcut → read focused window and screens off the main actor → `SnapCalculator` → apply → update `FrameHistory` and `SnapCycle`. Does nothing for excluded apps, full-screen windows, while displays are reconfiguring, or while a restore is running. Without Accessibility it shows the existing onboarding.
- **Move Window menu** (`App/WindowActionsMenu.swift`): a submenu in the menu bar menu with every action, its glyph and its current shortcut, for when a shortcut is unknown or taken. The menu doesn't activate Vibe Station, so it acts on the app you were using.
- Auto-save needs no change: a snapped window fires the existing AXObserver, so the location's layout picks it up.
- **Settings becomes tabbed** (`TabView` in the Settings scene): **General** (today's sections), **Shortcuts**, **Snap Areas** (phase 10). The Shortcuts tab is a two-column grid: label, a small glyph, and a `KeyboardShortcuts.Recorder` with a clear button. Glyphs are drawn by running `SnapCalculator` on a unit screen, so they can never disagree with the real result. A "Restore defaults" button resets every binding.

**Default bindings** (⌃⌥ = Control-Option)
| Action | Keys | Action | Keys |
|---|---|---|---|
| Left / right half | ⌃⌥← / ⌃⌥→ | Maximize | ⌃⌥↩ |
| Top / bottom half | ⌃⌥↑ / ⌃⌥↓ | Almost maximize | none |
| Center half | none | Maximize height | ⌃⌥⇧↑ |
| Top left / top right | ⌃⌥U / ⌃⌥I | Make smaller / larger | ⌃⌥- / ⌃⌥= |
| Bottom left / bottom right | ⌃⌥J / ⌃⌥K | Center | ⌃⌥C |
| First / center / last third | ⌃⌥D / ⌃⌥F / ⌃⌥G | Restore | ⌃⌥⌫ |
| First / last two thirds | ⌃⌥E / ⌃⌥T | Next / previous display | ⌃⌥⌘→ / ⌃⌥⌘← |
| Save / restore layout | ⌃⌥⌘S / ⌃⌥⌘R | | |

**Tests first:** `SnapCalculatorTests` (every action on a single screen, a screen with an offset menu bar and Dock, a screen above and left of the main one, odd sizes and rounding), `SnapCycleTests`, `FrameHistoryTests` (bounded, immutable), display-order tests. App tests for the runner with fake ports (excluded app, no focused window, reconfiguring, permission missing).

**Manual (`docs/TESTING.md`, Phase 9):** each default shortcut on Finder, Safari, Terminal, VS Code and an Electron app on two displays; press Left Half three times to see ½ → ⅔ → ⅓; Restore after a snap; rebind and clear a shortcut and relaunch; with another snapping utility running, the clashing combo shows as unavailable.

### Phase 10: snap areas (drag to snap)
**VibeCore**
- `Model/SnapZone.swift`: 8 zones (four corners, top, bottom, left, right edges). `SnapZoneAction`: none, a single `WindowAction`, or a compound: **"half, top/bottom half near corners"** (left/right edges: the side half, but the top or bottom half when the cursor is within the corner band of that edge) and **"thirds, drag toward center"** (bottom edge: the third under the cursor; moving inward from an outer third widens it to two thirds).
- `Model/SnapAreaConfig.swift`: zone → action map plus the four toggles. Defaults: corners → quarters, top → maximize, left/right → the half compound, bottom → the thirds compound. Validated when loaded from `UserDefaults` (unknown values fall back to defaults).
- `Geometry/SnapZoneResolver.swift`: cursor + screen frame + `SnapMetrics` (edge margin 5 pt, corner size 60 pt (140 pt beside an edge shared with another screen), corner band 1/6 of the edge) → zone → resolved `WindowAction`.
- `State/DragSnapSession.swift`: pure state machine. Events: `mouseDown(windowID, frame)`, `dragged(cursor, windowFrame?)`, `mouseUp`. Outputs: `showFootprint(Rect)`, `hideFootprint`, `apply(WindowAction)`, `restoreSize(Rect)`. It treats a drag as a **move** only when the window's origin changes and its size does not (resizes are ignored), and does unsnap restore on the first move of a window whose frame still equals its last snapped frame in `FrameHistory`, keeping the cursor at the same relative spot on the title bar.

**Adapters**
- `MacAdapters/MouseDragMonitor.swift`: `NSEvent.addGlobalMonitorForEvents` for left mouse down / dragged / up, installed only while snapping is on. Drag events only arrive during a drag, so there is still no polling. It reads the window under the cursor with `AXUIElementCopyElementAtPosition` on mouse-down, and re-reads its frame only until the drag is confirmed as a move (at most a few reads), then works from the cursor alone. It recalculates only when the zone changes.
- `MacAdapters/FootprintOverlay.swift`: one reused borderless, non-activating `NSPanel` that ignores the mouse, sits above normal windows, and shows a translucent rounded rect. Animates between frames when "Animate footprint" is on.
- Haptics: `NSHapticFeedbackManager` `.alignment` when entering a zone, if enabled.

**Snap Areas tab:** the four toggles (snap by dragging, restore size when unsnapped, haptic feedback, animate footprint) and a 3×3 grid of pickers around a screen preview (our own drawing: rounded rect with the desktop picture from `NSWorkspace.desktopImageURL`, gradient fallback). Each picker lists None, the compounds and every `WindowAction`.

**macOS tiling clash:** macOS 15's own "Drag windows to screen edges to tile" (Desktop & Dock) fights drag-to-snap. Read `com.apple.WindowManager` `EnableTilingByEdgeDrag` and `EnableTopTilingByEdgeDrag` (drag to the menu bar to fill); when either is on, show a note in the tab with a button that opens Desktop & Dock settings. We never change that setting ourselves.

**Tests first:** `SnapZoneResolverTests` (every zone, corner bands, thirds-toward-center, multi-screen with screens above/left, cursor exactly on the boundary), `DragSnapSessionTests` (move vs resize, cancel by dragging back out, unsnap restore once, mouse-up without a zone), `SnapAreaConfigTests` (round-trip, bad stored values).

**Manual (`docs/TESTING.md`, Phase 10):** drag to each of the 8 zones on both displays; footprint appears and snaps on release; drag back out cancels; unsnapping restores size; resizing from a corner never snaps; each toggle works and survives a restart; Activity Monitor shows 0% CPU idle and no change in memory after 200 drags; the macOS tiling note appears when that setting is on.

### Risks specific to phases 9–10
| Risk | Mitigation |
|---|---|
| Another snapping utility holds the same shortcuts or also snaps on drag | Recorder shows the clash; README and the Snap Areas tab tell you to turn the other one off |
| macOS's built-in edge tiling fights ours | Detect the setting and point to it (above) |
| Apps that resize slowly or animate (Electron, Chrome) | Reuse the restore pass's `AXEnhancedUserInterface` toggle and read-back; one second attempt |
| The global mouse monitor costs CPU while dragging | Work only on zone changes; no AX reads after the drag is confirmed; no timers |
| The new dependency breaks a Swift or macOS update | Exact pinned version; it only touches the app target and can be swapped for our own recorder |

## Execution workflow

### Per-phase loop
Every phase runs this loop, and no phase starts until the one before it has been pushed:

1. **Write tests first** (RED) for the phase's VibeCore logic; run `swift test` and confirm they fail.
2. **Implement** until the tests pass (GREEN), then refactor.
3. **Test the phase** (all must pass before committing):
   - `swift test --package-path Packages/VibeCore`: unit tests, with coverage ≥ 80% (`--enable-code-coverage`)
   - `xcodegen generate && xcodebuild -scheme VibeStation -destination 'platform=macOS,arch=arm64' build test`
   - Launch the built app and run that phase's section of the manual checklist in `docs/TESTING.md` (with real monitor plug/unplug where the phase needs it)
   - Re-run earlier phases' checklist items that the change touches (regression)
4. **Code review:** a review subagent goes over the phase diff; fix critical and high issues.
5. **Commit and push to `main`:**
   ```
   git add -A && git commit -m "feat: phase N <name>" && git push origin main
   ```
   Use conventional commit types (`feat`, `fix`, `test`, `chore`, `docs`). Small, self-contained commits inside a phase are fine, but the phase isn't done until its tested state is pushed.
6. **Tag** the phase: `git tag phase-N && git push origin phase-N`, so it's easy to roll back to the last good phase.

If a test fails in step 3, fix it in the same phase; don't push red builds to `main`.

### Model routing
The orchestrating session (Opus) owns the plan, the tricky logic, and reviews. Self-contained work is handed to cheaper subagents through the Agent tool's `model` option:

| Model | Use for | Examples |
|---|---|---|
| **Haiku** | Boilerplate with an obvious right answer, small isolated edits | XcodeGen `project.yml`, Info.plist and entitlements, Codable models, JSON export/import, `SMAppService` login item, test fixtures, `docs/TESTING.md` checklists |
| **Sonnet** | Most implementation: well-specified features against known APIs | `CGDisplayProvider`, `AXWindowProvider`, Geometry conversion and its tests, menu bar and settings UI, restore pipeline, hardening fixes |
| **Opus** | Concurrency, state, private APIs, and anything with subtle failure modes | Display state machine and the freeze-on-reconfigure logic, WindowMatcher design, auto-save/restore coordination, SpacesBridge, phase reviews |

Rules of thumb:
- Hand a subagent one bounded task with the files it owns, the tests to make pass, and the done criteria from the phase table.
- The orchestrator always runs the phase tests itself after a subagent finishes. Subagents don't commit or push; the orchestrator does that once the phase is green.
- If a Haiku or Sonnet task fails its tests twice, escalate it to the next model up instead of retrying.

Rough effort: phases 0–4 (the core value) about 1–2 weeks of evenings; 5–6 a few more days; 7 is open-ended.

---

## Test strategy
- **Unit tests (VibeCore, aim for 90%+):** fingerprint stability and fuzzy matching, the WindowMatcher table, coordinate conversion across monitor arrangements (left, right, above, different scales), store round-trip and migration, and the state machine with fake display events (including the begin → end burst).
- **Integration:** adapters against a small test app (`Fixtures/TestWindowApp`) that opens known windows; run locally because CI runners don't have Accessibility permission.
- **Manual E2E checklist:** hotplug, sleep/wake, lid close, dock unplug, 3 Chrome windows, VS Code with 2 projects, a full-screen app, an excluded app, a fresh install with no permission.

## Risks
| Risk | Mitigation |
|---|---|
| Windows piled onto the laptop screen overwrite the saved layout | Freeze on `BeginConfiguration`; only save in `STABLE` |
| Apps that ignore or fight AX (some Electron, Java, Qt) | Second pass after a delay; per-app retry count; report failures |
| Identical monitors with no serial | Use UUID, then arrangement to tell them apart |
| Accessibility grant lost on rebuild | Fixed signing identity |
| Private Spaces APIs break on an OS update | Off by default, isolated behind a protocol, fails safely |
| Window titles change (documents, tabs) | Fuzzy title match, then order fallback |

## Open items for later
- Per-location "launch these apps" list, separate from the remembered layout
- Wi-Fi network as an extra signal to tell locations apart
