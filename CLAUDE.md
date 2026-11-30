# CLAUDE.md

Vibe Station is a macOS menu bar app that recognises the connected monitor set as a named location, remembers each location's window layout, and restores it (launching missing apps) on reconnect. Full plan: `docs/PLAN.md`.

## Stack
- Swift 6, macOS 15+, arm64 only
- AppKit + SwiftUI `MenuBarExtra`; no Dock icon (`LSUIElement`)
- XcodeGen (`project.yml` is the source of truth; `.xcodeproj` is generated and ignored)
- SwiftFormat and SwiftLint for style; gitleaks for secrets

## Setup
```bash
./scripts/bootstrap.sh   # brew bundle, git hooks, Config/Local.xcconfig, xcodegen
./scripts/install.sh     # Release build into /Applications, then launch it
./scripts/release.sh     # Developer ID signed, notarized DMG published as a GitHub release
                         # (--dry-run: no publish; --publish-only: retry a failed upload)
```

## Build and test
```bash
swift test --package-path Packages/VibeCore --enable-code-coverage
xcodegen generate && xcodebuild -scheme VibeStation -destination 'platform=macOS,arch=arm64' build test
swiftformat --lint .
swiftlint
```

## Architecture rules
- `VibeCore` is pure Swift. It must not import AppKit or ApplicationServices.
- All OS access goes through protocols in `Packages/VibeCore/Sources/VibeCore/Ports/`. Adapters in `Sources/MacAdapters/` implement them and stay thin.
- Use immutable value types. Create new values instead of mutating existing ones.
- Files under 800 lines (aim for 200-400). Functions under 50 lines. Nesting at most 4 levels.
- Handle errors explicitly. Never swallow them silently. No hardcoded values; use constants or config.
- Validate data at system boundaries (OS callbacks, JSON loaded from disk, imports).
- No polling. The app is event-driven and should idle at about 0% CPU.

## Per-phase loop
Follow the loop in `docs/PLAN.md` ("Execution workflow"). In short:
1. Write tests first (Swift Testing) and confirm they fail.
2. Implement until they pass, then refactor.
3. Run the phase tests: the VibeCore tests with coverage of 80% or more, the Xcode build and test, and the phase section of `docs/TESTING.md` by hand. Re-run earlier checklist items the change touches.
4. Review the phase diff. Fix critical and high issues.
5. Commit with `<type>: <description>` (types: feat, fix, refactor, docs, test, chore, perf, ci), then push to `main`.
6. Tag the phase: `git tag phase-N && git push origin phase-N`.

Never push a red build to `main`. Do not start a phase until the previous one is pushed.

## Model routing
| Model | Use for |
|---|---|
| Haiku | Boilerplate with an obvious answer: `project.yml`, Info.plist and entitlements, Codable models, JSON export/import, login item, test fixtures, `docs/TESTING.md` checklists |
| Sonnet | Most implementation against known APIs: `CGDisplayProvider`, `AXWindowProvider`, Geometry and its tests, menu bar and settings UI, restore pipeline, hardening fixes |
| Opus | Concurrency, state and private APIs: display state machine and freeze-on-reconfigure, WindowMatcher design, auto-save and restore coordination, SpacesBridge, phase reviews |

Hand subagents one bounded task with the files they own, the tests to pass, and the done criteria from the phase table. The orchestrator runs the phase tests itself and does the commit and push. If a Haiku or Sonnet task fails its tests twice, escalate it to the next model up.

## Git and secrets
- Never commit `Config/Local.xcconfig`, team IDs, certificates, provisioning profiles, API keys, or tokens.
- Never commit the Sparkle private key. Only its public half (`SPARKLE_PUBLIC_KEY` in `project.yml`) belongs in the repo.
- Keep `Package.resolved` tracked.
- The pre-commit hook runs SwiftFormat, SwiftLint, gitleaks and a 5 MB file-size check. Do not bypass it with `--no-verify`.

## Reference
- `docs/PLAN.md`: architecture, phases, risks, and the full plan
- `docs/TESTING.md`: manual checklist, one section per phase
- `README.md`: user-facing overview and requirements
