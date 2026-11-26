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

_To be written at the start of this phase._

## Phase 1: Displays

_To be written at the start of this phase._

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
