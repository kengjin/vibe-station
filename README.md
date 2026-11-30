# Vibe Station

**Keep the vibes of your workstation.** Plug into your desk and every window is right where you left it.

Vibe Station is a menu bar app for macOS. It recognises which set of monitors is connected (a named location), remembers the window layout for that location, and puts windows back where they were when you reconnect, launching any missing apps along the way.

[![Vibe Station product film](docs/promo/poster.jpg)](docs/promo/vibe-station-film.mp4)

▶ [Watch the 50-second product film](docs/promo/vibe-station-film.mp4) (MP4 with sound). The animated source is [docs/promo/vibe-station-film.html](docs/promo/vibe-station-film.html).

## Window management

Vibe Station also moves the window you're working in:

- **Keyboard shortcuts** for halves, quarters, thirds, maximize, center, resize, next/previous display and restore, starting from the ⌃⌥ set (⌃⌥← for the left half). Press a half again to step through ½, ⅔ and ⅓. Rebind or clear any of them in Settings ▸ Shortcuts.
- **Move Window menu** in the menu bar, with every action, for when you don't remember a shortcut.
- **Snap areas:** drag a window to a screen edge or corner and let go to snap it there. Choose what each edge and corner does in Settings ▸ Snap Areas. Turn off macOS's own "Drag windows to…" tiling in Desktop & Dock so the two don't fight.

If you used another window-snapping app, quit it so its shortcuts don't clash.

## Status

All planned phases are done (see [docs/PLAN.md](docs/PLAN.md)). Desktop (Spaces) support is experimental and off by default.

## Install

### With Homebrew

```bash
brew tap kengjin/vibe-station https://github.com/kengjin/vibe-station
brew trust kengjin/vibe-station
brew install --cask vibe-station
```

`brew trust` is needed because Homebrew won't load casks from a third-party tap until you trust it. Then turn on Accessibility access (step 4 below). Vibe Station updates itself from then on (see below). `brew uninstall --zap --cask vibe-station` also removes saved layouts and settings.

### By hand

1. Download `VibeStation-<version>.dmg` from the [latest release](https://github.com/kengjin/vibe-station/releases/latest) and open it.
2. Drag Vibe Station onto the Applications folder, then eject the disk image.
3. Open it. It's signed with a Developer ID certificate and notarized by Apple, so it opens like any other app.
4. When asked, turn on Vibe Station in System Settings ▸ Privacy & Security ▸ Accessibility. It needs this to read and move windows.
5. Optional: Settings… (⌘, in the menu) ▸ Open at login.

Release 0.1.0 wasn't notarized: if you have it, macOS asks you to approve it under Privacy & Security ▸ Open Anyway. 0.1.1 and later don't need that.

### Updates

From version 0.4.0, Vibe Station checks for new versions once a day and offers to install them; choose **Check for Updates…** in the menu to check now, or turn automatic checks off in Settings ▸ General ▸ Updates. Updates are signed and verified before they're installed, and Accessibility access carries over. Versions before 0.4.0 can't update themselves: replace the app once by hand (or with `brew upgrade --cask vibe-station`).

## Requirements

- macOS 15 Sequoia or later
- Apple silicon (arm64)
- Accessibility permission, granted at runtime in System Settings > Privacy & Security > Accessibility

To build from source you also need Xcode 16 or later and [Homebrew](https://brew.sh).

## Getting started

```bash
git clone <repo-url> vibe-station
cd vibe-station
./scripts/bootstrap.sh
```

The bootstrap script installs the tools in the `Brewfile`, enables the git hooks in `scripts/hooks`, and creates `Config/Local.xcconfig` from the example. Open `Config/Local.xcconfig` and set `DEVELOPMENT_TEAM` to your Apple Developer team ID. That file is git-ignored, so your team ID never leaves your machine.

To install and run it, build a Release copy into `/Applications`:

```bash
./scripts/install.sh
```

Grant Accessibility access when asked. Run the same script again to update. "Open at login" in Settings starts the copy in `/Applications`.

## Development commands

```bash
# Unit tests for the core package, with coverage
swift test --package-path Packages/VibeCore --enable-code-coverage

# Generate the Xcode project, then build and test the app
xcodegen generate
xcodebuild -scheme VibeStation -destination 'platform=macOS,arch=arm64' build test

# Format and lint
swiftformat --lint .
swiftlint

# Build, sign, notarize and check the release disk image without publishing
# (drop --dry-run to publish; needs a Developer ID certificate and a notarytool profile, see the script)
./scripts/release.sh --dry-run

# If only the GitHub upload failed, publish the already-notarized disk image without notarizing again
./scripts/release.sh --publish-only
```

## Project layout

- `App/`: the menu bar app (SwiftUI `MenuBarExtra`, settings, Info.plist)
- `Packages/VibeCore/`: pure Swift logic (models, matching, geometry, storage), with no AppKit
- `Sources/MacAdapters/`: thin adapters over the macOS APIs (displays, windows, launching)
- `Config/`: shared signing settings and the local override example
- `scripts/`: bootstrap script and git hooks
- `docs/`: the plan and the manual test checklist

## Experimental: desktops (Spaces)

Settings ▸ Desktops can remember which desktop each window is on. macOS has no
public API for this, so Vibe Station uses four private, read-only system calls
(also used by tools like yabai and AltTab). They are looked up when the app runs:
if a macOS update removes one, the feature switches itself off. If Apple changed
one's behaviour without renaming it, results could be wrong, so the feature is off
by default and logs the macOS version it runs on. It never moves windows between
desktops (macOS blocks that for normal apps).

## Privacy

All data stays local. Layouts are stored only in `~/Library/Application Support/VibeStation`. The only network request is the update check, which downloads the update feed from GitHub; it sends no information about you or your Mac, and you can turn it off in Settings.
