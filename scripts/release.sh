#!/usr/bin/env bash
# Builds Vibe Station signed with your Developer ID certificate, notarizes and
# staples it, checks it with Gatekeeper, zips it, and publishes it as a GitHub
# release tagged v<MARKETING_VERSION> from project.yml.
#
# Needs, once per Mac:
#   - a "Developer ID Application" certificate in the login keychain
#     (the team comes from DEVELOPMENT_TEAM in Config/Local.xcconfig);
#   - a notarytool keychain profile, created with
#       xcrun notarytool store-credentials "vibe-station-notary" --apple-id <email> --team-id <team>
#     (override the name with NOTARY_PROFILE=...).
#
# Usage: ./scripts/release.sh [--dry-run]
#   --dry-run builds, signs, notarizes and checks the zip, but publishes nothing.
set -euo pipefail

cd "$(dirname "$0")/.."
readonly derived="build/ReleaseDist"
readonly dist="build/dist"
readonly app="${derived}/Build/Products/Release/VibeStation.app"
readonly signing_identity="Developer ID Application"
readonly notary_profile="${NOTARY_PROFILE:-vibe-station-notary}"

fail() {
  echo "error: $*" >&2
  exit 1
}

dry_run=false
if [[ "${1:-}" == "--dry-run" ]]; then
  dry_run=true
fi

version="$(awk '/MARKETING_VERSION:/ && !found++ {print $2}' project.yml)"
[[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "couldn't read a version like 1.2.3 from project.yml (got '${version}')"
readonly tag="v${version}"
readonly zip="${dist}/VibeStation-${version}.zip"

if [[ "${dry_run}" == false ]]; then
  [[ -z "$(git status --porcelain)" ]] || fail "commit or stash your changes first; a release must match a commit"
  if gh release view "${tag}" >/dev/null 2>&1; then
    fail "release ${tag} already exists; bump MARKETING_VERSION in project.yml"
  fi
fi

security find-identity -v -p codesigning | grep -q "\"${signing_identity}: " \
  || fail "no ${signing_identity} certificate in the keychain"
xcrun notarytool history --keychain-profile "${notary_profile}" >/dev/null 2>&1 \
  || fail "notarytool profile '${notary_profile}' is missing or can't sign in; see the header of this script"

# --- Build and sign ----------------------------------------------------------
# Developer ID signing for this build only; everyday builds keep Local.xcconfig's identity.
# --timestamp is required for notarization; base entitlements would add get-task-allow,
# which notarization rejects.
xcodegen generate --quiet
rm -rf "${derived}" "${dist}"
xcodebuild -scheme VibeStation -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "${derived}" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="${signing_identity}" \
  OTHER_CODE_SIGN_FLAGS="--timestamp" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  build -quiet

codesign --verify --deep --strict "${app}"
signer="$(codesign -dvv "${app}" 2>&1 | awk -F= '/^Authority=/ && !found++ {print $2}')"
[[ "${signer}" == "${signing_identity}:"* ]] || fail "signed by '${signer:-ad-hoc}', expected ${signing_identity}"
if codesign -d --entitlements - --xml "${app}" 2>/dev/null | grep -q "get-task-allow"; then
  fail "the app has the get-task-allow entitlement, which notarization rejects"
fi

# --- Notarize and staple -----------------------------------------------------
mkdir -p "${dist}"
readonly upload="${dist}/VibeStation-${version}-upload.zip"
ditto -c -k --keepParent "${app}" "${upload}"
echo "Submitting to Apple's notary service (usually a few minutes)..."
result="$(xcrun notarytool submit "${upload}" --keychain-profile "${notary_profile}" --wait --output-format json)"
status="$(plutil -extract status raw - <<< "${result}" 2>/dev/null || echo unknown)"
submission="$(plutil -extract id raw - <<< "${result}" 2>/dev/null || echo unknown)"
if [[ "${status}" != "Accepted" ]]; then
  echo "Notarization ${status} (submission ${submission}). Apple's log:" >&2
  xcrun notarytool log "${submission}" --keychain-profile "${notary_profile}" >&2 || true
  fail "notarization was not accepted"
fi
rm -f "${upload}"

# Attach the approval to the app, so it opens without a warning even offline.
xcrun stapler staple "${app}"
xcrun stapler validate "${app}"
assessment="$(spctl --assess --type execute -vv "${app}" 2>&1)"
grep -q "source=Notarized Developer ID" <<< "${assessment}" || fail "Gatekeeper doesn't accept the app: ${assessment}"

ditto -c -k --keepParent "${app}" "${zip}"
checksum="$(shasum -a 256 "${zip}" | awk '{print $1}')"
echo "Built ${zip}"
echo "Signed by:  ${signer}"
echo "Gatekeeper: Notarized Developer ID (stapled)"
echo "SHA-256:    ${checksum}"

if [[ "${dry_run}" == true ]]; then
  echo "Dry run: nothing published."
  exit 0
fi

# --- Publish ------------------------------------------------------------------
notes="$(mktemp)"
trap 'rm -f "${notes}"' EXIT
cat > "${notes}" <<NOTES
Vibe Station ${version} for macOS 15+ on Apple silicon.

**Keep the vibes of your workstation.** Vibe Station recognises which monitors are connected, remembers each location's window layout, and puts windows back (launching missing apps) when you reconnect.

### Install
1. Download \`VibeStation-${version}.zip\`, unzip it, and move \`VibeStation.app\` to \`/Applications\`.
2. Open it, and turn on Vibe Station in System Settings ▸ Privacy & Security ▸ Accessibility.

Signed with a Developer ID certificate and notarized by Apple.

SHA-256: \`${checksum}\`
NOTES

gh release create "${tag}" "${zip}" --target "$(git rev-parse HEAD)" \
  --title "Vibe Station ${version}" --notes-file "${notes}"
