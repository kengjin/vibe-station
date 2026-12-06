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

Setup: the signed Release build, an already named location, and several apps open across both displays (include one app with 2+ windows, one minimised window, and one open dialog or Settings panel).

- [x] Before access is granted, the menu shows "Grant Accessibility Access…" and Save Layout Now is disabled
- [x] "Grant Accessibility Access…" shows the system prompt and opens Privacy & Security ▸ Accessibility. Turn Vibe Station on, and within a few seconds the grant button disappears and Save Layout Now is enabled.
- [x] Rebuild and relaunch: access is still granted (stable signing)
- [x] Save Layout Now (⌃⌥⌘S) shows "Saved N windows from M apps at <time>", and the menu shows "Saved layout: N windows, M apps"
- [x] `locations.json` has a `pinnedLayout` for the current location, with one record per standard window. Dialogs, panels, full-screen windows and tiny windows aren't included, and the minimised window has `"isMinimized": true`.
- [x] Each window's `displayKey` matches the display it's on, and its `frameInDisplay` roughly matches its position on that display
- [ ] On an unnamed ("New location") set of displays, Save Layout Now is disabled with the hint "Name this location to save its layout"
- [ ] "Show Saved Layouts in Finder" reveals `locations.json`
- [ ] A frozen app doesn't hang the save (each app has a 0.3 s Accessibility timeout)

Known limit: the Accessibility API normally lists only windows on the current Space. Windows on other desktops aren't saved until Phase 7.
- [x] Apps whose running-app entry is stale (process ID -1, seen with Device Hub and TextEdit) are still read: apps are found from window owners by their real process ID
- [ ] Not yet checked: a minimised window is saved with `"isMinimized": true`; the unnamed-location hint; "Show Saved Layouts in Finder"; behaviour with a frozen app

Diagnostics: each save logs how many windows it read and skipped (per-app counts and each skipped window with its reason are debug-level, so add `--debug`). To see them, run `/usr/bin/log show --last 5m --predicate 'subsystem == "dev.vibestation.VibeStation"' --style compact` (use the full path: zsh has a `log` builtin).

_Last run 2026-11-27 with the built-in display and the DELL U4025QW: 8 windows saved, and positions match the window server exactly (Device Hub at 956,899 324×718 on the Dell). Automated: 80 VibeCore tests (about 95% line coverage), 19 app tests._

## Phase 3: Restore (running apps)

Setup: a location with a saved layout (Save Layout Now), and the apps in it running.

- [x] Drag several windows to the wrong place or size, including at least one onto the other display. Restore Layout (⌃⌥⌘R) puts each back within about 2 pt, and the summary reads "Restored N windows…".
- [x] With another app in front (menu closed), ⌃⌥⌘R restores the layout and ⌃⌥⌘S saves it. Browser ⌘R still reloads.
- [x] Restoring again straight away reports them as "already in place" and moves nothing
- [ ] Device Hub returns to its saved size, not just its position (size → position → size)
- [ ] An app with two windows (e.g. two Chrome windows) gets each window back in its own spot (matched by title)
- [ ] Minimise a window that was saved open: Restore un-minimises it and puts it back
- [ ] Chrome or an Electron app (Claude, Cursor) moves without a long animation and lands on target (enhanced UI is turned off while moving)
- [ ] Quit an app that's in the layout: the summary says "1 app not running" (launching it is Phase 4)
- [ ] Close one of an app's windows: the summary says "1 window not found"
- [ ] Dialogs, panels and windows on other desktops are never moved
- [x] Restore never changes `locations.json` (check its timestamp)
- [x] Log check: `/usr/bin/log show --last 5m --predicate 'subsystem == "dev.vibestation.VibeStation"' --style compact` shows the restore summary, plus a "Move failed" line for any window that couldn't be moved

## Phase 4: Auto

Setup: the "Home" location with its monitor connected. Watch the log in a terminal:
`/usr/bin/log stream --predicate 'subsystem == "dev.vibestation.VibeStation"' --style compact`

Note: restore uses the pinned layout ("Save Layout Now") when there is one, otherwise the auto-saved one. Auto-save only ever writes the auto layout.

- [x] Move or resize a window and leave it. About 2 s later the log shows "Auto-saved N windows", and `locations.json` has a new `layout.capturedAt`
- [ ] Dragging a window around continuously doesn't log a save until you stop
- [ ] Switching between apps without moving anything doesn't rewrite `locations.json`
- [x] Unplug the monitor. The log shows no "Auto-saved" while macOS piles windows onto the laptop screen, and the saved Home layout is unchanged afterwards
- [x] Plug the monitor back in. Within a few seconds, with no clicks, the windows go back and the menu shows "Restored N windows…"
- [ ] Quit an app in the layout (e.g. Preview), then unplug and replug. It's launched in the background and its window is put back; the summary says "1 app launched"
- [ ] ⌃⌥⌘R also launches a quit app from the layout
- [ ] Quitting and relaunching Vibe Station doesn't move any windows (no restore at launch)
- [ ] Unplug and replug quickly (within about a second): only one restore runs, and the log may show "Restore abandoned" for the first
- [x] Idle CPU: with nothing moving, Activity Monitor shows Vibe Station at about 0% CPU
- [x] Settings… (⌘, in the menu) opens a Settings window in front. Turn off "Save layout automatically": moving a window no longer logs "Auto-saved". The setting survives quitting and relaunching. Reconnect restore still works with it off

## Phase 5: Naming & management

Setup: at least three locations. Make extra ones by naming each display set you can produce: monitor plugged in, laptop only, and lid closed (clamshell) with the monitor.

- [x] The menu bar shows the current location's name, and it changes within about 2 s of plugging or unplugging
- [x] Locations ▸ lists every location alphabetically, with ✓ on the current one. Each one's submenu shows its display count, window count, and when its layout was saved
- [x] Rename This Location… changes the name in the menu bar straight away, and it survives quitting and relaunching
- [x] Locations ▸ (another location) ▸ Rename… renames that one without changing the current one
- [x] Renaming to a name another location already has (any capitalisation) is refused with a clear message
- [x] Locations ▸ (another location) ▸ Delete… asks first. After Delete, it's gone from the list and from `locations.json`
- [x] Deleting the current location turns the menu bar into "New location", and Name this location… works again
- [x] Restore uses the newer layout: Save Layout Now, then move a window and wait for "Auto-saved". Unplug and replug: the moved window stays where you moved it
- [x] The "Saved layout" line in the menu shows the time of the layout restore will use

## Phase 6: Extras

Setup: install with `./scripts/install.sh`, so the app runs from `/Applications`. The Accessibility grant may need re-approving for the new location.

- [x] Settings ▸ Open at login: turn it on. It appears in System Settings ▸ General ▸ Login Items. Log out and in: Vibe Station starts by itself
- [x] Turn Open at login off: it's gone from Login Items
- [x] Settings ▸ Excluded apps ▸ Add App…: pick an app (e.g. Preview). Save Layout Now: the saved layout has no Preview windows. Move a Preview window and restore: it isn't moved. Quit Preview and restore: it isn't launched
- [x] Remove the app from the list with the minus button: it's saved and restored again
- [x] The excluded list and the auto-save switch are still set after quitting and relaunching
- [x] Export Locations… writes a JSON file you can read
- [x] Rename a location, then Import Locations… with that file: after the confirmation it says "0 added, N replaced", and the old name is back
- [x] Importing a file that isn't an export (e.g. any other .json) shows an error and changes nothing
- [x] `locations.json.bak` holds the file from before the import

## Phase 7: Spaces (experimental)

Setup: two or more desktops on the monitor (Mission Control ▸ +). Settings ▸ Desktops ▸ turn on "Remember which desktop each window is on". Watch the log (`category == "Spaces"` and `AppCoordinator`).

- [x] With the switch off (the default), nothing changes from Phase 6, and the log never mentions Spaces
- [x] Put a window on desktop 2, go back to desktop 1, and Save Layout Now. `locations.json` has that window with `"spaceIndex" : 2`, and the windows on desktop 1 have `"spaceIndex" : 1`
- [x] Auto-save while on desktop 1 no longer drops the desktop-2 window from the layout
- [x] Mess up windows on both desktops, stay on desktop 1, and restore. Desktop-1 windows go back; the summary says "1 window on other desktops"
- [x] Switch to desktop 2: within about a second the window there goes back, and the menu shows "This desktop: Restored 1 window"
- [x] Drag a window from desktop 2 to desktop 1 and restore: it isn't moved back to desktop 2, and nothing else is moved into its place
- [x] Unplug and replug while windows are waiting: switching desktop afterwards doesn't move them with the old targets
- [x] Turn the switch off: saves stop recording desktops, and switching desktop does nothing

## Phase 8: Hardening

Watch the log: `/usr/bin/log stream --predicate 'subsystem == "dev.vibestation.VibeStation"' --style compact`

- [x] Sleep and wake (Apple menu ▸ Sleep, then wake): no "Auto-saved" while asleep. After waking, the layout is restored and no quit apps are launched
- [x] Display sleep (wait for the screens to turn off, or `pmset displaysleepnow`): the same as above
- [x] Close the lid with the monitor, keyboard and mouse connected (clamshell): it's a different location from lid open. Name it, and its own layout is saved and restored
- [x] Open the lid again: back to the lid-open location, with its layout restored
- [x] Unplug and replug at the office: quit apps from the layout are still launched (arriving from elsewhere)
- [x] Dock with daisy-chained monitors: they connect one after another, and once all are connected the right location and layout are restored (an in-between set may briefly show as "New location")
- [x] Two identical monitors without serial numbers: plug them into different ports (or swap them). The location is still recognised, and each monitor gets the windows saved on that side
- [x] An app that doesn't respond (e.g. one stuck in a long task): a restore doesn't hang. The summary counts its windows as "couldn't be moved", and the log shows "App not responding"
- [ ] Memory after 24 h of normal use: `footprint $(pgrep -x VibeStation) | grep "phys_footprint:"` is under 30 MB
- [ ] Idle CPU after 24 h: about 0% in Activity Monitor

## Review fixes (after phase 8)

- [ ] Press ⌃⌥⌘R twice quickly: the second shows "A restore is already running" and windows don't jump twice
- [ ] Start a restore that launches an app, and unplug and replug the monitor while it runs: one restore finishes, then the reconnect restore runs (the log never shows two "Restore finished" lines at the same moment)
- [ ] Quit Vibe Station, edit `locations.json` and give one window `"width" : -5`, then relaunch: the location still loads, and a restore says "1 window skipped (damaged saved position)" while the other windows restore
- [ ] Quit Vibe Station, replace `locations.json` with `not json`, then relaunch: the menu says the file was kept as `locations.json.unreadable-<date>`, and that file still holds `not json` after you name a location

## Phase 9: Window shortcuts

Setup: quit any other window-snapping utility, so the ⌃⌥ shortcuts are free. Two displays where possible. Watch the log (`category == "WindowActions"`).

- [x] Each default shortcut moves the focused window on Finder, Safari, Terminal, VS Code and an Electron app (e.g. Slack): halves ⌃⌥←→↑↓, quarters ⌃⌥U/I/J/K, thirds ⌃⌥D/F/G/E/T, maximize ⌃⌥↩, maximize height ⌃⌥⇧↑, smaller/larger ⌃⌥-/=, center ⌃⌥C
- [x] Windows stay clear of the menu bar and the Dock, on both displays
- [x] Press ⌃⌥← three times: the window covers ½, then ⅔, then ⅓ of the screen; a fourth press goes back to ½. Moving the window by hand in between starts again at ½
- [x] ⌃⌥⌫ after a few snaps puts the window back where it was before the first one; pressing it again does nothing
- [x] ⌃⌥⌘→ and ⌃⌥⌘← move the window to the next and previous display, keeping its relative place, and wrap around
- [x] A fixed-size window (e.g. System Settings) moves to the right edge on ⌃⌥→ without resizing; ⌃⌥= does nothing
- [x] An app with a minimum width (e.g. Xcode) on ⌃⌥G (last third) ends up against the right edge, not hanging off it
- [x] Full-screen windows and excluded apps aren't moved
- [x] Settings ▸ Shortcuts lists every action with a glyph that matches what it does. Record a new shortcut, clear one and relaunch: both changes stuck, and the menu shows the new Save/Restore shortcuts
- [x] Recording a combination another app uses shows a warning; Restore Defaults brings every default back
- [x] With another snapping utility running first, its clashing shortcuts don't fire Vibe Station's actions, and nothing crashes
- [x] After a snap, auto-save picks up the new frame (the log shows "Auto-saved" about 2 s later)
- [x] Menu ▸ Move Window lists every action with its picture and current shortcut. Clicking one moves the window of the app you were using (not Vibe Station's), and a rebound shortcut shows up there after reopening the menu

## Phase 10: Snap areas

Setup: turn off macOS's own "Drag windows to screen edges to tile" (System Settings ▸ Desktop & Dock) and quit any other snapping utility. Two displays where possible. Watch the log (`category == "SnapAreas"`).

- [x] Drag a window by its title bar to each of the 8 zones on both displays: a footprint appears, and releasing snaps the window to it (corners → quarters, top → maximize, left/right → halves, bottom → thirds)
- [x] Left and right edges near the top or bottom corner give the top or bottom half
- [x] Along the bottom edge, the footprint is a third at the far ends and widens to two thirds as you move inward; the middle gives the center third
- [x] Dragging back out of a zone hides the footprint, and releasing then doesn't snap
- [x] Dragging a window across to the other display doesn't snap at the edge they share
- [x] On a screen with another display beside it, the corners next to that display still snap to quarters (corners reach 60 pt along each edge, 140 pt beside a shared edge)
- [x] Drag a snapped window away: it goes back to its earlier size under the cursor. Turning off "Restore window size when unsnapped" stops this
- [x] Resizing a window from its edge or corner never snaps; selecting text by dragging never snaps
- [x] ⌃⌥⌫ after a drag snap puts the window back where it was before
- [x] Each picker's choice works; changes and all four switches survive a relaunch. "Snap windows by dragging" off stops all of it
- [x] Haptic feedback (on a Force Touch trackpad) taps once per zone; Animate footprint slides it between zones
- [x] Excluded apps and full-screen windows never snap
- [x] With macOS edge tiling turned on, the Snap Areas tab shows the warning and its button opens Desktop & Dock
- [x] Activity Monitor: 0% CPU while idle, and memory doesn't grow after 200 drags

## Software updates (Sparkle)

Setup: `SPARKLE_PUBLIC_KEY` set in project.yml, the matching private key in the login keychain, and two releases made with `./scripts/release.sh` (call them A and B, B newer). Watch the log (`category == "Updates"`).

- [ ] A build with an empty `SPARKLE_PUBLIC_KEY` has no "Check for Updates…" menu item, and Settings ▸ General ▸ Updates explains updates aren't set up
- [ ] `Contents/Frameworks/Sparkle.framework` has no `XPCServices`, `lipo -archs` shows only arm64 for its binaries, and `codesign --verify --deep --strict` passes on the app
- [ ] B's release has `appcast.xml` beside the disk image, and `https://github.com/kengjin/vibe-station/releases/latest/download/appcast.xml` serves it
- [ ] In A, Check for Updates… comes to the front, shows B's notes, then installs B and relaunches it; the menu then shows B's version
- [ ] After updating, Accessibility access is still granted and saved layouts are still there
- [ ] With A in the background, a scheduled check (`defaults write dev.vibestation.VibeStation SULastCheckTime -date "2000-01-01"`, then relaunch) doesn't pop a window; the menu shows "Update to B…", and choosing it opens the update window
- [ ] "Check for updates automatically" off stops scheduled checks and survives a relaunch; "Last checked" updates after a check
- [ ] With no network, Check for Updates… shows Sparkle's error and the app carries on
- [ ] A Homebrew install updated by Sparkle isn't listed by `brew outdated --cask` (the cask has `auto_updates true`)
- [ ] Activity Monitor: 0% CPU while idle with automatic checks on

## Sleep, wake and diagnostics

Setup: a saved layout at a location with an external monitor, and the screen set to require a password after sleep. The diagnostic log is `~/Library/Logs/VibeStation/VibeStation.log` (info level and up; rotated at 1 MB, one older file kept as `VibeStation.log.1`).

- [ ] Sleep the Mac with the lid or  ▸ Sleep, wait a minute, wake and unlock. Windows go back to their saved places and the log shows "System notification" lines for sleep, wake and unlock, then "Auto-restore requested" and "Restore finished"
- [ ] Right after unlocking, a window shortcut (⌃⌥←) works without opening the menu first
- [ ] Repeat five times, including once where the monitor goes to sleep before the Mac. The log never shows "Auto-restore skipped: no Accessibility access"; a refused read while asleep shows "keeping access" instead
- [ ] A shortcut pressed while displays are still settling logs "Shortcut … dropped:" with the reason
- [ ] Export Diagnostics… saves a .txt with the app version, macOS version, Accessibility "(app's view / system)", displays, saved locations and the log. It has no window titles
- [ ] Remove Vibe Station from Accessibility: the menu shows "Grant Accessibility Access…" and the report says "no / no"
