#!/usr/bin/env bash
set -euo pipefail

VERSION="${CONCORD_VERSION:-v0.1.1+3}"
FILE_VER="${VERSION/+/.}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BIN_DIR="$ROOT_DIR/bin"
mkdir -p "$BIN_DIR"

OS="$(uname -s)"
ARCH="$(uname -m)"

case "$OS-$ARCH" in
  Darwin-arm64)
    ASSET="concord-${FILE_VER}-aarch64-apple-darwin"
    OUT="concord"
    ;;
  Darwin-x86_64)
    ASSET="concord-${FILE_VER}-x86_64-apple-darwin"
    OUT="concord"
    ;;
  Linux-aarch64|Linux-arm64)
    ASSET="concord-${FILE_VER}-aarch64-unknown-linux-gnu"
    OUT="concord"
    ;;
  Linux-x86_64)
    ASSET="concord-${FILE_VER}-x86_64-unknown-linux-gnu"
    OUT="concord"
    ;;
  MINGW*-x86_64|MSYS*-x86_64|CYGWIN*-x86_64)
    ASSET="concord-${FILE_VER}-x86_64-pc-windows-msvc.exe"
    OUT="concord.exe"
    ;;
  MINGW*-aarch64|MSYS*-aarch64|CYGWIN*-aarch64)
    ASSET="concord-${FILE_VER}-aarch64-pc-windows-msvc.exe"
    OUT="concord.exe"
    ;;
  *)
    echo "Unsupported platform: $OS-$ARCH" >&2
    exit 1
    ;;
esac

ENCODED_VER="${VERSION//+/%2B}"
BASE_URL="https://github.com/concord-net/concord/releases/download/${ENCODED_VER}"

echo "Fetching SHA256SUMS for ${VERSION}..."
curl -sSL -o "$BIN_DIR/SHA256SUMS" "${BASE_URL}/SHA256SUMS"

EXPECTED="$(grep -E "  ${ASSET}\$" "$BIN_DIR/SHA256SUMS" | awk '{print $1}')"
if [ -z "$EXPECTED" ]; then
  echo "Asset ${ASSET} not found in SHA256SUMS" >&2
  exit 1
fi

echo "Downloading ${ASSET}..."
curl -sSL -o "$BIN_DIR/${OUT}" "${BASE_URL}/${ASSET}"

if command -v shasum >/dev/null 2>&1; then
  ACTUAL="$(shasum -a 256 "$BIN_DIR/${OUT}" | awk '{print $1}')"
else
  ACTUAL="$(sha256sum "$BIN_DIR/${OUT}" | awk '{print $1}')"
fi

if [ "$ACTUAL" != "$EXPECTED" ]; then
  echo "SHA256 mismatch! expected=${EXPECTED} actual=${ACTUAL}" >&2
  rm -f "$BIN_DIR/${OUT}"
  exit 1
fi

chmod +x "$BIN_DIR/${OUT}"
if [ "$OS" = "Darwin" ]; then
  xattr -d com.apple.quarantine "$BIN_DIR/${OUT}" 2>/dev/null || true
fi
rm -f "$BIN_DIR/SHA256SUMS"

echo "Verified Concord installed to ${BIN_DIR}/${OUT}"
"$BIN_DIR/${OUT}" --version || true
