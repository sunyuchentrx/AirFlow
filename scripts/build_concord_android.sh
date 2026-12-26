#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT_DIR/android/app/src/main/jniLibs/arm64-v8a"
CONCORD_DIR="${CONCORD_SRC_DIR:-/tmp/concord-src}"
NDK_DIR="${ANDROID_NDK_HOME:-$HOME/Library/Android/sdk/ndk/27.2.12479018}"

if [ ! -d "$NDK_DIR" ]; then
  echo "Android NDK not found at: $NDK_DIR" >&2
  echo "Set ANDROID_NDK_HOME to your NDK directory." >&2
  exit 1
fi

if [ ! -d "$CONCORD_DIR" ]; then
  echo "Cloning concord-net/concord into $CONCORD_DIR..."
  git clone --depth 1 https://github.com/concord-net/concord.git "$CONCORD_DIR"
fi

echo "Ensuring Rust target aarch64-linux-android..."
rustup target add aarch64-linux-android

TOOLCHAIN="$NDK_DIR/toolchains/llvm/prebuilt/darwin-x86_64"
if [ -d "$NDK_DIR/toolchains/llvm/prebuilt/darwin-arm64" ]; then
  TOOLCHAIN="$NDK_DIR/toolchains/llvm/prebuilt/darwin-arm64"
fi

export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$TOOLCHAIN/bin/aarch64-linux-android24-clang"
export CC_aarch64_linux_android="$TOOLCHAIN/bin/aarch64-linux-android24-clang"
export AR_aarch64_linux_android="$TOOLCHAIN/bin/llvm-ar"

echo "Building libconcord.so for arm64-v8a..."
(
  cd "$CONCORD_DIR"
  cargo build --release --target aarch64-linux-android -p concord-android
)

mkdir -p "$OUT_DIR"
cp "$CONCORD_DIR/target/aarch64-linux-android/release/libconcord.so" "$OUT_DIR/libconcord.so"
echo "Done: $OUT_DIR/libconcord.so"
