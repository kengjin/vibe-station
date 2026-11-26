# Manual Testing Checklist

Run the checklist for each phase by hand before pushing that phase. Tick each item when it has been run and passed. Re-run the items from earlier phases that a change touches.

## Phase H: repo hygiene

- [x] Fresh clone, then `./scripts/bootstrap.sh` runs to completion, and `git status` is clean afterwards
- [x] Stage a Swift file that breaks a lint rule (e.g. a force unwrap or a line over 160 characters), then `git commit`. The commit is blocked.
- [x] Stage a file containing a fake AWS key (e.g. `AKIA` followed by 16 uppercase letters). The commit is blocked by gitleaks.
- [x] Stage a file larger than 5 MB (e.g. `dd if=/dev/urandom of=big.bin bs=1m count=6`). The commit is blocked and the file is named. Unstage and delete it afterwards.
- [x] `git check-ignore Config/Local.xcconfig` prints the path, and `git ls-files Config` does not list `Config/Local.xcconfig`
- [x] Formatting violation (`struct  Ugly{let a:Int}`) blocked by swiftformat; a clean Swift file commits

_Last run 2026-11-26 on a scratch copy of the repo: all passed._

## Phase 0: Scaffold

- [x] `./scripts/bootstrap.sh` (or `xcodegen generate`) generates `VibeStation.xcodeproj`
- [x] `swift test --package-path Packages/VibeCore` passes
- [x] `xcodebuild -scheme VibeStation -destination 'platform=macOS,arch=arm64' build test` passes
- [x] Launch the built app (`open build/.../VibeStation.app`, any built path): the menu bar shows the icon and "No location", there is no Dock icon, and no window opens
- [x] The menu shows "Vibe Station 0.1.0" and "Quit Vibe Station" (⌘Q), which quits the app
- [x] `git status` is clean after a build (the `.xcodeproj` and `build/` are ignored)
- [x] Idle memory is under 30 MB: `footprint -p $(pgrep -x VibeStation) | grep phys_footprint:` (this matches Activity Monitor's Memory column; `ps` RSS also counts shared system frameworks, so it reads about 85 MB)

_Last run 2026-11-26: release build, 17 MB footprint, 0% CPU idle, 216 KB app, VibeCore coverage 100%. Menu dropdown and ⌘Q confirmed by hand._

## Phase 1: Displays

Setup: a Mac with an external monitor. Start from a clean slate with `rm -f ~/Library/Application\ Support/VibeStation/locations.json*` and launch the Release build.

- [x] First launch with the monitor connected: the menu bar shows "New location". The menu lists both displays, with the built-in one marked "(built-in)".
- [x] "Name this location…" → enter `Office` → the menu bar shows "Office" and `locations.json` appears in `~/Library/Application Support/VibeStation/`
- [x] Unplug the monitor: the menu bar shows "Detecting…", then "New location" within about 2 s. The Displays section shows only the built-in screen.
- [x] Name it `Laptop` → the menu bar shows "Laptop"
- [x] Plug the monitor back in: the menu bar shows "Detecting…", then "Office" within about 2 s
- [x] Quit and relaunch: the correct name shows straight away (locations persist)
- [x] Let the displays sleep (`pmset displaysleepnow`), then wake: it stays on, or returns to, "Office", not "Laptop"
- [x] Naming with a blank name shows an error and changes nothing
- [x] Log check: `log show --last 5m --predicate 'subsystem == "dev.vibestation.VibeStation"' --info` shows "Entered location" / "Unknown location" lines, with no errors

_Last run 2026-11-26 with the built-in display and a DELL U4025QW: all passed. Automated: 39 VibeCore tests (91.6% line coverage), 11 app tests._

## Phase 2: Read windows

_To be written at the start of this phase._

## Phase 3: Restore (running apps)

_To be written at the start of this phase._

## Phase 4: Auto

_To be written at the start of this phase._

## Phase 5: Naming & management

_To be written at the start of this phase._

## Phase 6: Extras

_To be written at the start of this phase._

## Phase 7: Spaces (exp.)

_To be written at the start of this phase._

## Phase 8: Hardening

_To be written at the start of this phase._
