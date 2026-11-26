#!/usr/bin/env bash
# One-command setup for a fresh clone of Vibe Station.
set -euo pipefail

repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"

echo "==> Checking platform"
if [ "$(uname -s)" != "Darwin" ]; then
    echo "error: Vibe Station is a macOS app. Run this script on a Mac." >&2
    exit 1
fi
arch="$(uname -m)"
if [ "$arch" != "arm64" ]; then
    echo "warning: this Mac reports '$arch'. The app targets Apple silicon (arm64)." >&2
fi

echo "==> Checking Homebrew"
if ! command -v brew >/dev/null 2>&1; then
    echo "error: Homebrew is required. Install it from https://brew.sh and run this script again." >&2
    exit 1
fi

echo "==> Installing tools from Brewfile"
brew bundle --file Brewfile

echo "==> Installing git hooks"
git config core.hooksPath scripts/hooks
chmod +x scripts/hooks/pre-commit

echo "==> Local signing config"
if [ -f Config/Local.xcconfig ]; then
    echo "Config/Local.xcconfig already exists. Leaving it unchanged."
else
    cp Config/Local.xcconfig.example Config/Local.xcconfig
    echo "Created Config/Local.xcconfig. Set DEVELOPMENT_TEAM to your Apple Developer team ID in that file."
fi

echo "==> Generating Xcode project"
if [ -f project.yml ]; then
    xcodegen generate
else
    echo "project.yml not present yet (added in Phase 0) — skipping xcodegen"
fi

echo
echo "Setup summary"
echo "  Tools:        installed from Brewfile"
echo "  Git hooks:    core.hooksPath = scripts/hooks"
echo "  Signing:      edit DEVELOPMENT_TEAM in Config/Local.xcconfig"
echo "  Next step:    see README.md for build and test commands"
