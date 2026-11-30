#!/usr/bin/env bash
# Xcode build phase: slims the embedded Sparkle.framework, then signs it again.
#   - Removes the Intel (x86_64) code; Vibe Station only runs on Apple silicon.
#   - Removes the Installer and Downloader XPC services, which only sandboxed apps need.
# Runs after Xcode embeds and signs the framework and before it signs the app, so the
# app's signature covers the trimmed framework. Safe to run again on a trimmed copy.
set -euo pipefail

readonly keep_arch="arm64"
readonly framework="${TARGET_BUILD_DIR:?}/${FRAMEWORKS_FOLDER_PATH:?}/Sparkle.framework"
readonly version_dir="${framework}/Versions/B"

fail() {
  echo "error: trim-sparkle: $*" >&2
  exit 1
}

[[ -d "${version_dir}" ]] || fail "no Sparkle.framework (Versions/B) in ${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"

# Every Mach-O file in the framework that still holds more than one architecture.
thin_binaries() {
  local file archs
  while IFS= read -r -d '' file; do
    archs="$(lipo -archs "${file}" 2>/dev/null)" || continue
    [[ "${archs}" == "${keep_arch}" ]] && continue
    [[ " ${archs} " == *" ${keep_arch} "* ]] || fail "$(basename "${file}") has no ${keep_arch} code (${archs})"
    lipo -thin "${keep_arch}" "${file}" -output "${file}.thin"
    mv "${file}.thin" "${file}"
    echo "trim-sparkle: ${file#"${framework}/"} -> ${keep_arch}"
  done < <(find "${version_dir}" -type f -perm -u+x -print0)
}

remove_xpc_services() {
  rm -rf "${version_dir}/XPCServices"
  rm -f "${framework}/XPCServices"
}

# Inner code first, then the framework that seals it. The app itself is signed by Xcode later.
resign() {
  if [[ "${CODE_SIGNING_ALLOWED:-YES}" == "NO" ]]; then
    echo "trim-sparkle: code signing is off; not signing"
    return
  fi
  # Sign the framework like the app: ad-hoc only when the app itself is ad-hoc, so a
  # Developer ID app never ships an ad-hoc framework it would refuse to load.
  local identity="${EXPANDED_CODE_SIGN_IDENTITY:-}"
  if [[ -z "${identity}" ]]; then
    [[ "${CODE_SIGN_IDENTITY:--}" == "-" ]] \
      || fail "no signing identity resolved for '${CODE_SIGN_IDENTITY}'; can't re-sign Sparkle"
    identity="-"
  fi
  # OTHER_CODE_SIGN_FLAGS carries --timestamp for release builds; split on spaces on purpose.
  # shellcheck disable=SC2206
  local flags=(--force --sign "${identity}" --options runtime ${OTHER_CODE_SIGN_FLAGS:-})
  codesign "${flags[@]}" "${version_dir}/Autoupdate"
  codesign "${flags[@]}" "${version_dir}/Updater.app"
  codesign "${flags[@]}" "${framework}"
}

thin_binaries
remove_xpc_services
resign
