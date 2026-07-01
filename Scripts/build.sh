#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/.build/manual"
MODULE_CACHE="${ROOT_DIR}/.build/module-cache"
SDK_PATH="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"

ARCH="$(/usr/bin/uname -m)"
case "${ARCH}" in
  arm64)
    TARGET="arm64-apple-macos13.0"
    ;;
  x86_64)
    TARGET="x86_64-apple-macos13.0"
    ;;
  *)
    echo "Unsupported architecture: ${ARCH}" >&2
    exit 1
    ;;
esac

mkdir -p "${BUILD_DIR}" "${MODULE_CACHE}"

swiftc \
  -target "${TARGET}" \
  -sdk "${SDK_PATH}" \
  -module-cache-path "${MODULE_CACHE}" \
  -parse-as-library \
  -emit-library \
  -static \
  -emit-module \
  -module-name CodexPeekCore \
  "${ROOT_DIR}/Sources/CodexPeekCore/Models.swift" \
  "${ROOT_DIR}/Sources/CodexPeekCore/DisplayFormatter.swift" \
  "${ROOT_DIR}/Sources/CodexPeekCore/CodexRPCClient.swift" \
  "${ROOT_DIR}/Sources/CodexPeekCore/CodexUsageFetcher.swift" \
  -emit-module-path "${BUILD_DIR}/CodexPeekCore.swiftmodule" \
  -o "${BUILD_DIR}/libCodexPeekCore.a"

swiftc \
  -target "${TARGET}" \
  -sdk "${SDK_PATH}" \
  -module-cache-path "${MODULE_CACHE}" \
  -I "${BUILD_DIR}" \
  -L "${BUILD_DIR}" \
  -lCodexPeekCore \
  "${ROOT_DIR}/Sources/CodexPeek/AppDelegate.swift" \
  "${ROOT_DIR}/Sources/CodexPeek/main.swift" \
  -o "${BUILD_DIR}/CodexPeek"

echo "${BUILD_DIR}/CodexPeek"
