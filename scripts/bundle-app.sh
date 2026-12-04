#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
VERSION_FILE="${PACKAGE_DIR}/VERSION"

# shellcheck source=scripts/lib/version.sh
source "${PACKAGE_DIR}/scripts/lib/version.sh"

CONFIGURATION="debug"
if [[ "${1:-}" == "--release" ]]; then
  CONFIGURATION="release"
fi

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

echo "Building ClipCraftApp (${CONFIGURATION}, ${MARKETING_VERSION} build ${BUILD_NUMBER})..."
(
  cd "${PACKAGE_DIR}"
  swift build -c "${CONFIGURATION}" --product ClipCraftApp
)

BIN_DIR="$(cd "${PACKAGE_DIR}" && swift build -c "${CONFIGURATION}" --show-bin-path)"
EXECUTABLE_PATH="${BIN_DIR}/ClipCraftApp"
RESOURCE_BUNDLE_NAME="ClipCraft_ClipCraftCore.bundle"
RESOURCE_BUNDLE_PATH="${BIN_DIR}/${RESOURCE_BUNDLE_NAME}"

if [[ ! -x "${EXECUTABLE_PATH}" ]]; then
  echo "error: built executable not found at ${EXECUTABLE_PATH}" >&2
  exit 1
fi

if [[ ! -d "${RESOURCE_BUNDLE_PATH}" ]]; then
  echo "error: resource bundle not found at ${RESOURCE_BUNDLE_PATH}" >&2
  exit 1
fi

APP_BUNDLE="${PACKAGE_DIR}/.build/ClipCraft.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${EXECUTABLE_PATH}" "${MACOS_DIR}/ClipCraft"
chmod +x "${MACOS_DIR}/ClipCraft"

cp -R "${RESOURCE_BUNDLE_PATH}" "${RESOURCES_DIR}/${RESOURCE_BUNDLE_NAME}"
for LPROJ_DIR in "${RESOURCE_BUNDLE_PATH}/Contents/Resources/"*.lproj "${RESOURCE_BUNDLE_PATH}/"*.lproj; do
  if [[ -d "${LPROJ_DIR}" ]]; then
    cp -R "${LPROJ_DIR}" "${RESOURCES_DIR}/"
  fi
done

# Render the Ceramic Ivory icon from source and compile it into AppIcon.icns.
# No binary icon assets are tracked in git; the generator is the single source.
ICON_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/clipcraft-icon.XXXXXX")"
cleanup_icon_work_dir() { rm -rf "${ICON_WORK_DIR}"; }
trap cleanup_icon_work_dir EXIT

MASTER_ICON="${ICON_WORK_DIR}/AppIcon-1024.png"
echo "Rendering Ceramic Ivory icon..."
swift "${SCRIPT_DIR}/generate-icon.swift" "${MASTER_ICON}"

ICON_WIDTH="$(sips -g pixelWidth "${MASTER_ICON}" | awk '/pixelWidth/ { print $2 }')"
ICON_HEIGHT="$(sips -g pixelHeight "${MASTER_ICON}" | awk '/pixelHeight/ { print $2 }')"
if [[ "${ICON_WIDTH}" != "1024" || "${ICON_HEIGHT}" != "1024" ]]; then
  echo "error: generated icon must be 1024x1024, got ${ICON_WIDTH}x${ICON_HEIGHT}" >&2
  exit 1
fi

ICONSET_DIR="${ICON_WORK_DIR}/AppIcon.iconset"
mkdir -p "${ICONSET_DIR}"
for SIZE in 16 32 128 256 512; do
  sips -z "${SIZE}" "${SIZE}" "${MASTER_ICON}" --out "${ICONSET_DIR}/icon_${SIZE}x${SIZE}.png" >/dev/null
  sips -z "$((SIZE * 2))" "$((SIZE * 2))" "${MASTER_ICON}" --out "${ICONSET_DIR}/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"

cat > "${CONTENTS_DIR}/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>ClipCraft</string>
    <key>CFBundleExecutable</key>
    <string>ClipCraft</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.maccraft.clipcraft</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>zh-Hans</string>
    </array>
    <key>CFBundleName</key>
    <string>ClipCraft</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${MARKETING_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

# Ad-hoc signing keeps the app runnable locally; CODESIGN_IDENTITY lets a local
# self-signed certificate preserve macOS Accessibility (TCC) trust across rebuilds.
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
echo "Signing ClipCraft.app with identity: ${SIGN_IDENTITY}"
codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

echo "Bundled ClipCraft.app at: ${APP_BUNDLE}"
