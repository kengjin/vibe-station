# Vibe Station

Vibe Station is a menu bar app for macOS. It recognises which set of monitors is connected (a named location), remembers the window layout for that location, and puts windows back where they were when you reconnect, launching any missing apps along the way.

## Status

Early development. See [docs/PLAN.md](docs/PLAN.md) for the phased plan and current progress.

## Requirements

- macOS 15 Sequoia or later
- Apple silicon (arm64)
- Xcode 16 or later
- [Homebrew](https://brew.sh)
- Accessibility permission, granted at runtime in System Settings > Privacy & Security > Accessibility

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

All data stays local. Layouts are stored only in `~/Library/Application Support/VibeStation`. Nothing is sent over the network.
