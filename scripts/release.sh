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
# Usage: ./scripts/release.sh [--dry-run | --publish-only]
#   (none)          build, sign, notarize, check, then publish
#   --dry-run       build, sign, notarize and check, but publish nothing
#   --publish-only  publish the zip an earlier run already built and notarized, e.g. after a
#                   failed GitHub upload. Refused unless that zip came from the current commit,
#                   has the current version, and still passes Gatekeeper.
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

mode="release"
case "${1:-}" in
  "") ;;
  --dry-run) mode="dry-run" ;;
  --publish-only) mode="publish-only" ;;
  *) fail "unknown option '$1'; use --dry-run or --publish-only" ;;
esac

version="$(awk '/MARKETING_VERSION:/ && !found++ {print $2}' project.yml)"
[[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "couldn't read a version like 1.2.3 from project.yml (got '${version}')"
readonly tag="v${version}"
readonly zip="${dist}/VibeStation-${version}.zip"
# The commit the zip was built from, so --publish-only can't publish a stale build.
readonly zip_commit_file="${zip}.commit"

check_ready_to_publish() {
  [[ -z "$(git status --porcelain)" ]] || fail "commit or stash your changes first; a release must match a commit"
  if gh release view "${tag}" >/dev/null 2>&1; then
    fail "release ${tag} already exists; bump MARKETING_VERSION in project.yml"
  fi
}

# The team from Config/Local.xcconfig. Passed on the command line so Swift package targets
# (e.g. KeyboardShortcuts' resource bundle) sign with it too; they don't read the xcconfig.
read_team() {
  local team
  team="$(awk -F= '/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=/ {gsub(/[[:space:]]/, "", $2); print $2}' \
    Config/Local.xcconfig 2>/dev/null | tail -1)"
  [[ "${team}" =~ ^[A-Z0-9]{10}$ ]] || fail "set DEVELOPMENT_TEAM in Config/Local.xcconfig (a 10-character team ID)"
  echo "${team}"
}

check_signing_setup() {
  security find-identity -v -p codesigning | grep -q "\"${signing_identity}: " \
    || fail "no ${signing_identity} certificate in the keychain"
  xcrun notarytool history --keychain-profile "${notary_profile}" >/dev/null 2>&1 \
    || fail "notarytool profile '${notary_profile}' is missing or can't sign in; see the header of this script"
}

# Developer ID signing for this build only; everyday builds keep Local.xcconfig's identity.
# --timestamp is required for notarization; base entitlements would add get-task-allow,
# which notarization rejects.
build_and_sign() {
  local team
  team="$(read_team)"
  xcodegen generate --quiet
  rm -rf "${derived}" "${dist}"
  xcodebuild -scheme VibeStation -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "${derived}" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="${signing_identity}" DEVELOPMENT_TEAM="${team}" \
    OTHER_CODE_SIGN_FLAGS="--timestamp" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    build -quiet
  codesign --verify --deep --strict "${app}"
  local signer
  signer="$(codesign -dvv "${app}" 2>&1 | awk -F= '/^Authority=/ && !found++ {print $2}')"
  [[ "${signer}" == "${signing_identity}:"* ]] || fail "signed by '${signer:-ad-hoc}', expected ${signing_identity}"
  if codesign -d --entitlements - --xml "${app}" 2>/dev/null | grep -q "get-task-allow"; then
    fail "the app has the get-task-allow entitlement, which notarization rejects"
  fi
  echo "Signed by:  ${signer}"
}

notarize_and_staple() {
  mkdir -p "${dist}"
  local upload="${dist}/VibeStation-${version}-upload.zip"
  ditto -c -k --keepParent "${app}" "${upload}"
  echo "Submitting to Apple's notary service (usually a few minutes)..."
  local result status submission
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
  ditto -c -k --keepParent "${app}" "${zip}"
  git rev-parse HEAD > "${zip_commit_file}"
}

# Unzips the release zip and checks what users will get: right version, stapled,
# and accepted by Gatekeeper as notarized.
verify_zip() {
  [[ -f "${zip}" ]] || fail "${zip} not found; run without --publish-only to build it"
  local check
  check="$(mktemp -d)"
  ditto -x -k "${zip}" "${check}"
  local unpacked="${check}/VibeStation.app"
  local zipped_version
  zipped_version="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "${unpacked}/Contents/Info.plist")"
  [[ "${zipped_version}" == "${version}" ]] || fail "the zip holds version ${zipped_version}, expected ${version}"
  xcrun stapler validate "${unpacked}" >/dev/null || fail "the app in the zip has no stapled notarization"
  local assessment
  assessment="$(spctl --assess --type execute -vv "${unpacked}" 2>&1)"
  grep -q "source=Notarized Developer ID" <<< "${assessment}" || fail "Gatekeeper doesn't accept the app: ${assessment}"
  rm -rf "${check}"
  echo "Gatekeeper: Notarized Developer ID (stapled)"
}

check_zip_matches_commit() {
  [[ -f "${zip_commit_file}" ]] || fail "no record of which commit built ${zip}; rebuild without --publish-only"
  [[ "$(cat "${zip_commit_file}")" == "$(git rev-parse HEAD)" ]] \
    || fail "${zip} was built from another commit; rebuild without --publish-only"
}

# Optional "What's new" section for this version's release notes.
readonly whats_new="docs/release-notes/${version}.md"

publish() {
  local checksum notes
  checksum="$(shasum -a 256 "${zip}" | awk '{print $1}')"
  notes="$(mktemp)"
  local changes=""
  if [[ -f "${whats_new}" ]]; then
    changes="$(printf '### What'"'"'s new\n%s\n\n' "$(cat "${whats_new}")")"
  fi
  cat > "${notes}" <<NOTES
Vibe Station ${version} for macOS 15+ on Apple silicon.

${changes}

**Keep the vibes of your workstation.** Vibe Station recognises which monitors are connected, remembers each location's window layout, and puts windows back (launching missing apps) when you reconnect.

### Install
1. Download \`VibeStation-${version}.zip\`, unzip it, and move \`VibeStation.app\` to \`/Applications\`.
2. Open it, and turn on Vibe Station in System Settings ▸ Privacy & Security ▸ Accessibility.

Signed with a Developer ID certificate and notarized by Apple.

SHA-256: \`${checksum}\`
NOTES
  if ! gh release create "${tag}" "${zip}" --target "$(git rev-parse HEAD)" \
    --title "Vibe Station ${version}" --notes-file "${notes}"; then
    rm -f "${notes}"
    fail "publishing failed, but ${zip} is notarized; retry with ./scripts/release.sh --publish-only"
  fi
  rm -f "${notes}"
  update_cask "${checksum}"
}

# Points the Homebrew cask at the release just published. Commit and push it afterwards.
readonly cask="Casks/vibe-station.rb"

update_cask() {
  local checksum="$1"
  [[ -f "${cask}" ]] || fail "${cask} not found; the release is published, but update the cask by hand"
  sed -i '' -E \
    -e "s/^(  version )\"[^\"]*\"/\1\"${version}\"/" \
    -e "s/^(  sha256 )\"[0-9a-f]*\"/\1\"${checksum}\"/" \
    "${cask}"
  grep -q "version \"${version}\"" "${cask}" && grep -q "sha256 \"${checksum}\"" "${cask}" \
    || fail "couldn't update ${cask}; set version ${version} and sha256 ${checksum} by hand"
  echo "Updated ${cask} to ${version}. Commit and push it so 'brew upgrade' sees the release."
}

case "${mode}" in
  release | dry-run)
    [[ "${mode}" == "dry-run" ]] || check_ready_to_publish
    check_signing_setup
    build_and_sign
    notarize_and_staple
    verify_zip
    echo "Built ${zip} (SHA-256 $(shasum -a 256 "${zip}" | awk '{print $1}'))"
    if [[ "${mode}" == "dry-run" ]]; then
      echo "Dry run: nothing published."
      exit 0
    fi
    publish
    ;;
  publish-only)
    check_ready_to_publish
    check_zip_matches_commit
    verify_zip
    publish
    ;;
esac
