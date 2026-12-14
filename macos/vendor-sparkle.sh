#!/usr/bin/env bash
# Downloads the Sparkle 2 binary distribution and puts it into
# macos/vendor for Clover Terminal's auto-update (feature 4). Run by
# macos/build.sh when that folder is missing; you rarely need it alone.
#
# Sparkle is MIT-licensed (see macos/licenses/Sparkle.txt). The app links
# the framework, and build.sh signs update archives with sign_update.
# The binaries in the release are universal (arm64 + x86_64), so the app
# stays universal.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${SPARKLE_VERSION:-2.10.1}"
DEST="macos/vendor/Sparkle.framework"
TOOLS="macos/vendor/bin"
ARCHIVE_URL="https://github.com/sparkle-project/Sparkle/releases/download/$VERSION/Sparkle-$VERSION.tar.xz"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

curl -fsSL -o "$WORK/sparkle.tar.xz" "$ARCHIVE_URL"
tar -xJf "$WORK/sparkle.tar.xz" -C "$WORK"
rm -rf "$DEST"
mkdir -p "$DEST"
ditto "$WORK/Sparkle.framework" "$DEST"
mkdir -p "$TOOLS"
for tool in sign_update generate_appcast generate_keys; do
  ditto "$WORK/bin/$tool" "$TOOLS/$tool"
done
cp "$WORK/LICENSE" macos/licenses/Sparkle.txt
echo "Sparkle $VERSION vendored into macos/vendor (framework + bin tools)."
