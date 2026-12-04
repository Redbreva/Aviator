#!/bin/zsh
# Builds Aviator.app (Swift) and packages it for a GitHub release:
#   dist/Aviator-v<version>-macOS-arm64.dmg, .zip and SHA256SUMS-v<version>.txt
# Usage: ./package_release.sh 2.0
# (Leaves the v1.0 Python and Rust packages in dist/ alone.)
set -euo pipefail

cd "$(dirname "$0")"
VERSION="${1:-2.0}"
NAME="Aviator-v${VERSION}-macOS-arm64"

./bundle_app.sh

mkdir -p dist
rm -f "dist/${NAME}.zip" "dist/${NAME}.dmg" "dist/SHA256SUMS-v${VERSION}.txt"

ditto -c -k --norsrc --keepParent "Aviator.app" "dist/${NAME}.zip"

STAGE="$(mktemp -d)"
ditto --norsrc --noextattr "Aviator.app" "$STAGE/Aviator.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Aviator ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "dist/${NAME}.dmg" >/dev/null
rm -rf "$STAGE"

(cd dist && shasum -a 256 "${NAME}.dmg" "${NAME}.zip" > "SHA256SUMS-v${VERSION}.txt")
ls -l dist
cat "dist/SHA256SUMS-v${VERSION}.txt"
