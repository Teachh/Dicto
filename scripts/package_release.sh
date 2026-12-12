#!/usr/bin/env bash
# Zips build/Dicto.app as build/Dicto-<version>.zip and prints its SHA-256 for the Homebrew cask.
# Set SKIP_BUILD=1 to package an existing build/Dicto.app without rebuilding.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="${VERSION:-$(tr -d '[:space:]' < VERSION)}"
APP="$ROOT/build/Dicto.app"
ZIP="$ROOT/build/Dicto-$VERSION.zip"

if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
  VERSION="$VERSION" "$ROOT/scripts/build_app.sh"
fi
[[ -d "$APP" ]] || { echo "error: $APP not found." >&2; exit 1; }

rm -f "$ZIP"
# ditto keeps the code signature and extended attributes intact (plain zip can break them).
ditto -c -k --keepParent "$APP" "$ZIP"

SHA="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
echo
echo "✔ $ZIP"
echo "  version: $VERSION"
echo "  sha256:  $SHA"
echo
echo "Cask: version \"$VERSION\" / sha256 \"$SHA\""
