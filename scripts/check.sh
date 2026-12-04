#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_BUNDLE=false

# shellcheck source=scripts/lib/version.sh
source "${REPO_ROOT}/scripts/lib/version.sh"

if [[ "${1:-}" == "--bundle" ]]; then
  RUN_BUNDLE=true
fi

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/clang-module-cache}"
export SWIFT_MODULE_CACHE_PATH="${SWIFT_MODULE_CACHE_PATH:-/tmp/swift-module-cache}"

check_hardcoded_ui_strings() {
  local app_dir="$1"
  local failed=0

  # Scan common SwiftUI/AppKit user-facing UI constructors for bare localized literals.
  # Allows empty strings, pure symbols/keycaps, string interpolations without prose,
  # brand name "ClipCraft", and lines annotated with "// l10n-ignore".
  local matches
  matches="$(
    grep -rnE '(Text|Button|Toggle|LabeledContent|Picker)\([[:space:]]*"[^"]+"|\.help\([[:space:]]*"[^"]+"|NSMenuItem\([^)]*title:[[:space:]]*"[^"]+"|window\.title[[:space:]]*=[[:space:]]*"[^"]+"' "${app_dir}" \
      | grep -v 'l10n-ignore' \
      || true
  )"

  if [[ -z "${matches}" ]]; then
    return 0
  fi

  while IFS= read -r line; do
    # Extract the first quoted literal on the matched line
    local literal
    literal="$(printf '%s\n' "${line}" | sed -E 's/^[^"]*"([^"]*)".*$/\1/')"

    # Skip pure interpolations (strip \(...) expressions first)
    local stripped
    stripped="$(printf '%s\n' "${literal}" | sed -E 's/\\\([^)]*\)//g')"

    # Skip allowed non-localizable brand/keycap tokens or symbol-only strings
    if [[ -z "${stripped}" || "${stripped}" == "ClipCraft" || "${stripped}" == "Esc" ]]; then
      continue
    fi

    # Flag if literal contains >= 2 ASCII letters or any non-ASCII CJK character
    if printf '%s\n' "${stripped}" | LC_ALL=C grep -qE '[A-Za-z]{2,}' \
      || printf '%s\n' "${stripped}" | grep -q '[一-龥]'; then
      echo "error: hardcoded UI string detected (use typed localization key or '// l10n-ignore'):" >&2
      echo "  ${line}" >&2
      failed=1
    fi
  done <<< "${matches}"

  return "${failed}"
}

# Verifies an assembled .app bundle: Info.plist syntax, the declared .icns icon,
# CFBundleShortVersionString/CFBundleVersion parity with VERSION, and a strict
# code signature.
verify_app_bundle() {
  local app_bundle="$1"
  local plist="${app_bundle}/Contents/Info.plist"
  local display_path="${app_bundle#${REPO_ROOT}/}"

  if [[ ! -f "${plist}" ]]; then
    echo "error: bundled Info.plist missing at ${display_path}" >&2
    return 1
  fi

  plutil -lint "${plist}" >/dev/null

  local icon_name
  icon_name="$(plist_value "${plist}" CFBundleIconFile)"
  if [[ -z "${icon_name}" ]]; then
    echo "error: CFBundleIconFile missing from ${display_path}" >&2
    return 1
  fi
  if [[ ! -f "${app_bundle}/Contents/Resources/${icon_name}.icns" ]]; then
    echo "error: ${icon_name}.icns missing from ${display_path}/Contents/Resources" >&2
    return 1
  fi

  assert_plist_versions_match "${plist}" "${REPO_ROOT}/VERSION"

  codesign --verify --deep --strict "${app_bundle}"
}

echo "==> Checking ClipCraft"

# 1. Lint all .lproj/*.strings files
while IFS= read -r strings_file; do
  plutil -lint "${strings_file}" >/dev/null
  echo "  plutil OK: ${strings_file#${REPO_ROOT}/}"
done < <(find "${REPO_ROOT}/Sources" -name '*.strings' 2>/dev/null | sort)

# 2. Check for hardcoded user-facing strings in *App targets
for app_dir in "${REPO_ROOT}"/Sources/*App; do
  [[ -d "${app_dir}" ]] || continue
  check_hardcoded_ui_strings "${app_dir}"
  echo "  UI localization scan OK: ${app_dir#${REPO_ROOT}/}"
done

# 3. Run SwiftPM tests
(
  cd "${REPO_ROOT}"
  swift test --disable-sandbox
)

# 4. Optional .app bundle verification
if [[ "${RUN_BUNDLE}" == "true" ]]; then
  bash "${REPO_ROOT}/scripts/bundle-app.sh"
  verify_app_bundle "${REPO_ROOT}/.build/ClipCraft.app"
  echo "  Bundle, icon, version & codesign OK: .build/ClipCraft.app"
fi
