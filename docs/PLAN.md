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

### Why Swift and not Rust
Every hard part is an Apple framework: Accessibility (`AXUIElement`), CoreGraphics display APIs, `NSWorkspace`, `SMAppService` and the menu bar. Swift calls them directly. Rust would add an `objc2`/FFI layer and give no extra speed, because the app is event-driven and idles at about 0% CPU. Target footprint: **under 30 MB memory, 0% CPU at idle, no polling.**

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
- Global hotkey to re-apply the layout
- Per-location "launch these apps" list, separate from the remembered layout
- Wi-Fi network as an extra signal to tell locations apart
