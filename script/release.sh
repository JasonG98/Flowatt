#!/bin/bash
# Build the release zip and refresh Casks/flowatt.rb. Used by CI and locally.
# Usage: ./script/release.sh 0.1.0
set -euo pipefail

FLOWATT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$FLOWATT_ROOT"

if [[ $# -ne 1 || ! "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "用法：$0 主.次.修订（如 0.1.0）" >&2
  exit 2
fi
FLOWATT_VERSION="$1"

./script/build_and_run.sh --package --version "$FLOWATT_VERSION"
FLOWATT_ZIP="dist/release/Flowatt-$FLOWATT_VERSION.zip"
FLOWATT_SHA="$(shasum -a 256 "$FLOWATT_ZIP" | awk '{print $1}')"

# Keep the cask in this repo as the source of truth, then copy it to the tap.
/usr/bin/sed -i '' -E \
  -e "s/^  version \"[0-9.]+\"/  version \"$FLOWATT_VERSION\"/" \
  -e "s/^  sha256 \"[0-9a-f]{64}\"/  sha256 \"$FLOWATT_SHA\"/" \
  Casks/flowatt.rb

echo "版本：$FLOWATT_VERSION"
echo "sha256：$FLOWATT_SHA"
echo "产物：$FLOWATT_ZIP"
echo "cask：Casks/flowatt.rb"
