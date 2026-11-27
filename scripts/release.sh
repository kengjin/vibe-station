#!/usr/bin/env bash
# Builds a signed Release copy of Vibe Station, zips it, and publishes it as a
# GitHub release tagged v<MARKETING_VERSION> from project.yml.
#
# Signing comes from Config/Local.xcconfig (your Apple Development certificate),
# so updates keep their Accessibility grant. The app is not notarized.
#
# Usage: ./scripts/release.sh [--dry-run]   (--dry-run builds the zip but publishes nothing)
set -euo pipefail

cd "$(dirname "$0")/.."
readonly derived="build/ReleaseDist"
readonly dist="build/dist"
readonly app="${derived}/Build/Products/Release/VibeStation.app"

dry_run=false
if [[ "${1:-}" == "--dry-run" ]]; then
  dry_run=true
fi

version="$(awk '/MARKETING_VERSION:/ && !found++ {print $2}' project.yml)"
if [[ ! "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "error: couldn't read a version like 1.2.3 from project.yml (got '${version}')" >&2
  exit 1
fi
readonly tag="v${version}"
readonly zip="${dist}/VibeStation-${version}.zip"

if [[ "${dry_run}" == false ]]; then
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "error: commit or stash your changes first; a release must match a commit" >&2
    exit 1
  fi
  if gh release view "${tag}" >/dev/null 2>&1; then
    echo "error: release ${tag} already exists; bump MARKETING_VERSION in project.yml" >&2
    exit 1
  fi
fi

xcodegen generate --quiet
rm -rf "${derived}" "${dist}"
xcodebuild -scheme VibeStation -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "${derived}" build -quiet

codesign --verify --deep --strict "${app}"
signer="$(codesign -dvv "${app}" 2>&1 | awk -F= '/^Authority=/ && !found++ {print $2}')"
if [[ -z "${signer}" ]]; then
  echo "error: the app is ad-hoc signed; set up Config/Local.xcconfig with your certificate" >&2
  exit 1
fi

mkdir -p "${dist}"
ditto -c -k --keepParent "${app}" "${zip}"
checksum="$(shasum -a 256 "${zip}" | awk '{print $1}')"
echo "Built ${zip}"
echo "Signed by: ${signer}"
echo "SHA-256:   ${checksum}"

if [[ "${dry_run}" == true ]]; then
  echo "Dry run: nothing published."
  exit 0
fi

notes="$(mktemp)"
trap 'rm -f "${notes}"' EXIT
cat > "${notes}" <<NOTES
Vibe Station ${version} for macOS 15+ on Apple silicon.

**Keep the vibes of your workstation.** Vibe Station recognises which monitors are connected, remembers each location's window layout, and puts windows back (launching missing apps) when you reconnect.

### Install
1. Download \`VibeStation-${version}.zip\`, unzip it, and move \`VibeStation.app\` to \`/Applications\`.
2. Open it. It isn't notarized, so the first time go to System Settings ▸ Privacy & Security and click **Open Anyway**.
3. Turn on Vibe Station in System Settings ▸ Privacy & Security ▸ Accessibility.

SHA-256: \`${checksum}\`
NOTES

gh release create "${tag}" "${zip}" --target "$(git rev-parse HEAD)" \
  --title "Vibe Station ${version}" --notes-file "${notes}"
