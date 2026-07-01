#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="${ROOT_DIR}/.build/CodexPeek.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
VERSION="${CODEXPEEK_VERSION:-0.1.4}"

"${ROOT_DIR}/Scripts/build.sh" >/dev/null

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
cp "${ROOT_DIR}/.build/manual/CodexPeek" "${MACOS_DIR}/CodexPeek"
cp "${ROOT_DIR}/Assets/CodexPeekIcon.icns" "${RESOURCES_DIR}/CodexPeekIcon.icns"

cat > "${CONTENTS_DIR}/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>CodexPeek</string>
  <key>CFBundleIdentifier</key>
  <string>local.codexpeek</string>
  <key>CFBundleName</key>
  <string>CodexPeek</string>
  <key>CFBundleDisplayName</key>
  <string>CodexPeek</string>
  <key>CFBundleIconFile</key>
  <string>CodexPeekIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
PLIST

echo "${APP_DIR}"
