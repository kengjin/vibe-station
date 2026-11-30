#!/usr/bin/env bash
# Builds Vibe Station signed with your Developer ID certificate, notarizes and
# staples it, packs it into a signed and notarized disk image, checks both with
# Gatekeeper, and publishes the image as a GitHub release tagged v<MARKETING_VERSION>
# from project.yml, along with appcast.xml, the feed Sparkle reads to update installed copies.
#
# Needs, once per Mac:
#   - a "Developer ID Application" certificate in the login keychain
#     (the team comes from DEVELOPMENT_TEAM in Config/Local.xcconfig);
#   - a notarytool keychain profile, created with
#       xcrun notarytool store-credentials "vibe-station-notary" --apple-id <email> --team-id <team>
#     (override the name with NOTARY_PROFILE=...);
#   - Sparkle's EdDSA key pair, made with Sparkle's generate_keys (it lands in the
#     package checkout after a build: SourcePackages/artifacts/sparkle/Sparkle/bin). The
#     private key stays in the login keychain; back it up with `generate_keys -x <file>`,
#     since losing it strands every installed copy. Put the public key it prints in
#     SPARKLE_PUBLIC_KEY in project.yml.
#
# Usage: ./scripts/release.sh [--dry-run | --publish-only]
#   (none)          build, sign, notarize, check, then publish
#   --dry-run       build, sign, notarize and check, but publish nothing
#   --publish-only  publish the disk image an earlier run already built and notarized, e.g. after
#                   a failed GitHub upload. Refused unless that image came from the current commit,
#                   has the current version, and still passes Gatekeeper.
set -euo pipefail

cd "$(dirname "$0")/.."
readonly derived="build/ReleaseDist"
readonly dist="build/dist"
readonly app="${derived}/Build/Products/Release/VibeStation.app"
readonly signing_identity="Developer ID Application"
readonly notary_profile="${NOTARY_PROFILE:-vibe-station-notary}"
readonly sparkle_bin="${derived}/SourcePackages/artifacts/sparkle/Sparkle/bin"
readonly appcast="${dist}/appcast.xml"
minimum_macos="$(awk '/macOS:/ && !found++ {gsub(/"/, "", $2); print $2}' project.yml)"
readonly minimum_macos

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
[[ "${minimum_macos}" =~ ^[0-9]+(\.[0-9]+)*$ ]] || fail "couldn't read the macOS deployment target from project.yml (got '${minimum_macos}')"
readonly dmg="${dist}/VibeStation-${version}.dmg"
# The commit the disk image was built from, so --publish-only can't publish a stale build.
readonly dmg_commit_file="${dmg}.commit"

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

# The Sparkle public key the app is built with, from project.yml.
sparkle_public_key() {
  awk '/SPARKLE_PUBLIC_KEY:/ && !found++ {gsub(/"/, "", $2); print $2}' project.yml
}

# Fetches the Swift packages (and with them Sparkle's command-line tools) into the release
# build folder, without building.
resolve_packages() {
  xcodegen generate --quiet
  xcodebuild -resolvePackageDependencies -scheme VibeStation -derivedDataPath "${derived}" -quiet
  [[ -x "${sparkle_bin}/sign_update" ]] || fail "Sparkle's tools aren't in ${sparkle_bin}"
}

# The release must be signed with the private half of the key the app trusts, or no
# installed copy will accept it.
check_sparkle_key() {
  local expected actual
  expected="$(sparkle_public_key)"
  [[ -n "${expected}" ]] || fail "set SPARKLE_PUBLIC_KEY in project.yml; see the header of this script"
  actual="$("${sparkle_bin}/generate_keys" -p 2>/dev/null)" \
    || fail "no Sparkle private key in the login keychain; see the header of this script"
  [[ "${actual}" == "${expected}" ]] \
    || fail "the Sparkle key in the keychain doesn't match SPARKLE_PUBLIC_KEY in project.yml"
}

check_signing_setup() {
  security find-identity -v -p codesigning | grep -q "\"${signing_identity}: " \
    || fail "no ${signing_identity} certificate in the keychain"
  xcrun notarytool history --keychain-profile "${notary_profile}" >/dev/null 2>&1 \
    || fail "notarytool profile '${notary_profile}' is missing or can't sign in; see the header of this script"
  resolve_packages
  check_sparkle_key
}

# The full name of the certificate that signed the app, e.g. "Developer ID Application: Name (TEAM)".
app_signer() {
  codesign -dvv "${app}" 2>&1 | awk -F= '/^Authority=/ && !found++ {print $2}'
}

# Developer ID signing for this build only; everyday builds keep Local.xcconfig's identity.
# --timestamp is required for notarization; base entitlements would add get-task-allow,
# which notarization rejects.
build_and_sign() {
  local team
  team="$(read_team)"
  xcodegen generate --quiet
  # Keeps the fetched packages (and Sparkle's tools) from resolve_packages.
  rm -rf "${derived}/Build" "${dist}"
  xcodebuild -scheme VibeStation -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "${derived}" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="${signing_identity}" DEVELOPMENT_TEAM="${team}" \
    OTHER_CODE_SIGN_FLAGS="--timestamp" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    build -quiet
  codesign --verify --deep --strict "${app}"
  local signer
  signer="$(app_signer)"
  [[ "${signer}" == "${signing_identity}:"* ]] || fail "signed by '${signer:-ad-hoc}', expected ${signing_identity}"
  if codesign -d --entitlements - --xml "${app}" 2>/dev/null | grep -q "get-task-allow"; then
    fail "the app has the get-task-allow entitlement, which notarization rejects"
  fi
  local sparkle_signer
  sparkle_signer="$(codesign -dvv "${app}/Contents/Frameworks/Sparkle.framework" 2>&1 \
    | awk -F= '/^Authority=/ && !found++ {print $2}')"
  [[ "${sparkle_signer}" == "${signer}" ]] \
    || fail "Sparkle.framework is signed by '${sparkle_signer:-ad-hoc}', not '${signer}'"
  echo "Signed by:  ${signer}"
}

# Sends a file to Apple's notary service and waits; fails with Apple's log unless it's accepted.
notarize() {
  local file="$1"
  echo "Submitting $(basename "${file}") to Apple's notary service (usually a few minutes)..."
  local result status submission
  result="$(xcrun notarytool submit "${file}" --keychain-profile "${notary_profile}" --wait --output-format json)"
  status="$(plutil -extract status raw - <<< "${result}" 2>/dev/null || echo unknown)"
  submission="$(plutil -extract id raw - <<< "${result}" 2>/dev/null || echo unknown)"
  if [[ "${status}" != "Accepted" ]]; then
    echo "Notarization ${status} (submission ${submission}). Apple's log:" >&2
    xcrun notarytool log "${submission}" --keychain-profile "${notary_profile}" >&2 || true
    fail "notarization of $(basename "${file}") was not accepted"
  fi
}

# Notarizes the app and attaches the approval, so it opens without a warning even offline
# once it's copied out of the disk image.
notarize_app() {
  mkdir -p "${dist}"
  local upload="${dist}/VibeStation-${version}-upload.zip"
  ditto -c -k --keepParent "${app}" "${upload}"
  notarize "${upload}"
  rm -f "${upload}"
  xcrun stapler staple "${app}"
}

# A compressed disk image holding the stapled app and a link to /Applications to drag it
# onto. The image itself is signed, notarized and stapled too, so opening it raises no warning.
build_dmg() {
  local staging
  staging="$(mktemp -d)"
  ditto "${app}" "${staging}/VibeStation.app"
  ln -s /Applications "${staging}/Applications"
  hdiutil create -volname "Vibe Station" -srcfolder "${staging}" -format UDZO -ov -quiet "${dmg}"
  rm -rf "${staging}"
  codesign --sign "$(app_signer)" --timestamp "${dmg}"
  notarize "${dmg}"
  xcrun stapler staple "${dmg}"
  git rev-parse HEAD > "${dmg_commit_file}"
}

# Checks the app users will copy out of the image: right version, stapled, and accepted
# by Gatekeeper as notarized.
verify_packaged_app() {
  local packaged="$1"
  local packaged_version
  packaged_version="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "${packaged}/Contents/Info.plist")"
  [[ "${packaged_version}" == "${version}" ]] || fail "the disk image holds version ${packaged_version}, expected ${version}"
  local packaged_key
  packaged_key="$(/usr/libexec/PlistBuddy -c "Print SUPublicEDKey" "${packaged}/Contents/Info.plist" 2>/dev/null || true)"
  [[ -n "${packaged_key}" && "${packaged_key}" == "$(sparkle_public_key)" ]] \
    || fail "the app in the disk image doesn't carry SPARKLE_PUBLIC_KEY, so it couldn't update itself"
  xcrun stapler validate "${packaged}" >/dev/null || fail "the app in the disk image has no stapled notarization"
  local assessment
  assessment="$(spctl --assess --type execute -vv "${packaged}" 2>&1)"
  grep -q "source=Notarized Developer ID" <<< "${assessment}" || fail "Gatekeeper doesn't accept the app: ${assessment}"
}

# Checks the disk image is stapled and accepted by Gatekeeper, then mounts it and checks
# the app inside and the /Applications link.
verify_dmg() {
  [[ -f "${dmg}" ]] || fail "${dmg} not found; run without --publish-only to build it"
  xcrun stapler validate "${dmg}" >/dev/null || fail "the disk image has no stapled notarization"
  local assessment
  assessment="$(spctl --assess --type open --context context:primary-signature -vv "${dmg}" 2>&1)"
  grep -q "source=Notarized Developer ID" <<< "${assessment}" \
    || fail "Gatekeeper doesn't accept the disk image: ${assessment}"
  local mount
  mount="$(mktemp -d)"
  hdiutil attach "${dmg}" -readonly -nobrowse -noautoopen -mountpoint "${mount}" -quiet
  # In a subshell, so a failed check still detaches the image before the script stops.
  if ! (
    verify_packaged_app "${mount}/VibeStation.app"
    [[ -L "${mount}/Applications" ]] || fail "the disk image has no Applications link"
  ); then
    hdiutil detach "${mount}" -quiet || true
    exit 1
  fi
  hdiutil detach "${mount}" -quiet
  rmdir "${mount}"
  echo "Gatekeeper: Notarized Developer ID (disk image and app stapled)"
}

check_dmg_matches_commit() {
  [[ -f "${dmg_commit_file}" ]] || fail "no record of which commit built ${dmg}; rebuild without --publish-only"
  [[ "$(cat "${dmg_commit_file}")" == "$(git rev-parse HEAD)" ]] \
    || fail "${dmg} was built from another commit; rebuild without --publish-only"
}

# Optional "What's new" section for this version's release notes.
readonly whats_new="docs/release-notes/${version}.md"

# The "What's new" notes as simple HTML for Sparkle's update window: "- " lines become a
# list and **text** becomes bold. Everything else is escaped.
whats_new_html() {
  if [[ ! -f "${whats_new}" ]]; then
    echo "<p>Bug fixes and improvements.</p>"
    return
  fi
  echo "<ul>"
  sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' \
    -e 's/\*\*\([^*]*\)\*\*/<b>\1<\/b>/g' \
    -e '/^- /!d' -e 's/^- \(.*\)$/<li>\1<\/li>/' "${whats_new}"
  echo "</ul>"
}

# Writes appcast.xml: one item for this release, with the disk image's EdDSA signature.
# Installed copies read it from the latest release, so only the newest item is needed.
write_appcast() {
  local repo_url="$1"
  local signature
  signature="$("${sparkle_bin}/sign_update" "${dmg}")" || fail "Sparkle couldn't sign ${dmg}"
  [[ "${signature}" =~ ^sparkle:edSignature=\"[A-Za-z0-9+/=]+\"\ length=\"[0-9]+\"$ ]] \
    || fail "unexpected output from sign_update: ${signature}"
  cat > "${appcast}" <<APPCAST
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Vibe Station</title>
    <link>${repo_url}</link>
    <item>
      <title>Vibe Station ${version}</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>${version}</sparkle:version>
      <sparkle:shortVersionString>${version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${minimum_macos}</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>${repo_url}/releases/tag/${tag}</sparkle:fullReleaseNotesLink>
      <description><![CDATA[
$(whats_new_html)
      ]]></description>
      <enclosure url="${repo_url}/releases/download/${tag}/$(basename "${dmg}")" type="application/octet-stream" ${signature}/>
    </item>
  </channel>
</rss>
APPCAST
  xmllint --noout "${appcast}" || fail "${appcast} isn't valid XML"
}

publish() {
  local checksum notes repo_url
  [[ -x "${sparkle_bin}/sign_update" ]] || resolve_packages
  check_sparkle_key
  repo_url="$(gh repo view --json url --jq .url)" || fail "couldn't read the GitHub repository's URL"
  write_appcast "${repo_url}"
  checksum="$(shasum -a 256 "${dmg}" | awk '{print $1}')"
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
1. Download \`VibeStation-${version}.dmg\`, open it, and drag Vibe Station onto the Applications folder.
2. Open it, and turn on Vibe Station in System Settings ▸ Privacy & Security ▸ Accessibility.

Signed with a Developer ID certificate and notarized by Apple.

SHA-256: \`${checksum}\`
NOTES
  if ! gh release create "${tag}" "${dmg}" "${appcast}" --target "$(git rev-parse HEAD)" \
    --title "Vibe Station ${version}" --notes-file "${notes}"; then
    rm -f "${notes}"
    fail "publishing failed, but ${dmg} is notarized; retry with ./scripts/release.sh --publish-only"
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
    -e '/^  url "/ s/\.zip"$/.dmg"/' \
    "${cask}"
  grep -q "version \"${version}\"" "${cask}" && grep -q "sha256 \"${checksum}\"" "${cask}" \
    && grep -q '^  url ".*\.dmg"$' "${cask}" \
    || fail "couldn't update ${cask}; set version ${version} and sha256 ${checksum} by hand"
  echo "Updated ${cask} to ${version}. Commit and push it so 'brew upgrade' sees the release."
}

case "${mode}" in
  release | dry-run)
    [[ "${mode}" == "dry-run" ]] || check_ready_to_publish
    check_signing_setup
    build_and_sign
    notarize_app
    build_dmg
    verify_dmg
    echo "Built ${dmg} (SHA-256 $(shasum -a 256 "${dmg}" | awk '{print $1}'))"
    if [[ "${mode}" == "dry-run" ]]; then
      echo "Dry run: nothing published."
      exit 0
    fi
    publish
    ;;
  publish-only)
    check_ready_to_publish
    check_dmg_matches_commit
    verify_dmg
    publish
    ;;
esac
