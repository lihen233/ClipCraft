#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="${PACKAGE_DIR}"
VERSION_FILE="${PACKAGE_DIR}/VERSION"
DIST_DIR="${REPO_ROOT}/dist"

# shellcheck source=scripts/lib/version.sh
source "${PACKAGE_DIR}/scripts/lib/version.sh"

if [[ ! -f "${VERSION_FILE}" ]]; then
  echo "error: version file not found at ${VERSION_FILE}" >&2
  exit 1
fi

MARKETING_VERSION="$(version_file_value "${VERSION_FILE}" MARKETING_VERSION)"
BUILD_NUMBER="$(version_file_value "${VERSION_FILE}" BUILD_NUMBER)"

if [[ -z "${MARKETING_VERSION}" || -z "${BUILD_NUMBER}" ]]; then
  echo "error: ${VERSION_FILE} must define MARKETING_VERSION and BUILD_NUMBER" >&2
  exit 1
fi

bash "${SCRIPT_DIR}/bundle-app.sh" --release

APP_BUNDLE="${PACKAGE_DIR}/.build/ClipCraft.app"
INFO_PLIST="${APP_BUNDLE}/Contents/Info.plist"

if [[ ! -d "${APP_BUNDLE}" ]]; then
  echo "error: release app bundle not found at ${APP_BUNDLE}" >&2
  exit 1
fi

plutil -lint "${INFO_PLIST}" >/dev/null

assert_plist_versions_match "${INFO_PLIST}" "${VERSION_FILE}"

codesign --verify --deep --strict "${APP_BUNDLE}"

DIST_APP="${DIST_DIR}/ClipCraft.app"
ARCHIVE="${DIST_DIR}/ClipCraft-${MARKETING_VERSION}.zip"
DMG="${DIST_DIR}/ClipCraft-${MARKETING_VERSION}.dmg"

mkdir -p "${DIST_DIR}"
rm -rf "${DIST_APP}" "${ARCHIVE}" "${DMG}"
ditto "${APP_BUNDLE}" "${DIST_APP}"
ditto -c -k --keepParent "${DIST_APP}" "${ARCHIVE}"
codesign --verify --deep --strict "${DIST_APP}"

DMG_STAGING="$(mktemp -d "${TMPDIR:-/tmp}/clipcraft-dmg.XXXXXX")"
cleanup_dmg_staging() { rm -rf "${DMG_STAGING}"; }
trap cleanup_dmg_staging EXIT

ditto "${DIST_APP}" "${DMG_STAGING}/ClipCraft.app"
ln -s /Applications "${DMG_STAGING}/Applications"
hdiutil create -volname "ClipCraft ${MARKETING_VERSION}" \
  -srcfolder "${DMG_STAGING}" \
  -ov -format UDZO \
  "${DMG}" >/dev/null

echo "Packaged ClipCraft ${MARKETING_VERSION} (${BUILD_NUMBER})"
echo "  app: ${DIST_APP}"
echo "  zip: ${ARCHIVE}"
echo "  dmg: ${DMG}"
