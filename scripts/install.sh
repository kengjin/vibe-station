#!/usr/bin/env bash
# Builds a Release copy of Vibe Station and installs it in /Applications,
# replacing any older copy, then starts it. Open at login points at this copy.
set -euo pipefail

cd "$(dirname "$0")/.."
readonly derived="build/Release"
readonly app_name="VibeStation.app"
readonly target="/Applications/${app_name}"

xcodegen generate --quiet
xcodebuild -scheme VibeStation -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "${derived}" build -quiet

pkill -x VibeStation 2>/dev/null || true
rm -rf "${target}"
cp -R "${derived}/Build/Products/Release/${app_name}" "${target}"
open "${target}"
echo "Installed ${target}"
