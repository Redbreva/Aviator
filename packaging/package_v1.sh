#!/bin/zsh
# Builds the two v1 player downloads from a git tag:
#   dist/Aviator-v<version>-Python.zip
#   dist/Aviator-v<version>-Rust-macOS-arm64.zip
#   dist/SHA256SUMS.txt
# Usage: packaging/package_v1.sh 1.0 [tag]   (tag defaults to v<version>)
# The Rust app is built and signed (ad hoc) in a temporary folder outside
# iCloud Drive, whose extended attributes make codesign fail.
set -euo pipefail

cd "$(dirname "$0")/.."
REPO="$PWD"
VERSION="${1:?usage: package_v1.sh VERSION [TAG]}"
TAG="${2:-v$VERSION}"
PY="Aviator-v${VERSION}-Python"
RS="Aviator-v${VERSION}-Rust-macOS-arm64"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SRC="$WORK/src"
mkdir -p "$SRC"
git archive --format=tar "$TAG" | tar -x -C "$SRC"

# --- Python: the game in PYTHON/, the launcher and docs at the top ----------
mkdir -p "$WORK/$PY/PYTHON"
cp -R "$SRC/PYTHON/aviator" "$SRC/PYTHON/main.py" "$SRC/PYTHON/requirements.txt" "$WORK/$PY/PYTHON/"
cp "$SRC/packaging/Play Aviator.command" "$WORK/$PY/"
chmod +x "$WORK/$PY/Play Aviator.command"
cp "$SRC/packaging/README-Python.txt" "$WORK/$PY/README.txt"
cp "$SRC/CONTROLS.md" "$SRC/FLIGHT_MANUAL.md" "$WORK/$PY/"

# --- Rust: build, bundle as Aviator.app, sign ----------------------------------
(cd "$SRC/RUST" && CARGO_TARGET_DIR="$WORK/target" cargo build --release --offline --quiet)
APP="$WORK/$RS/Aviator.app"
mkdir -p "$APP/Contents/MacOS"
cp "$WORK/target/release/acornsoft_aviator" "$APP/Contents/MacOS/"
sed -e 's#<string>Acornsoft AVIATOR (Rust)</string>#<string>Aviator</string>#' \
    -e 's#<string>Acornsoft AVIATOR (1983 Rust)</string>#<string>Aviator</string>#' \
    -e "s#<string>1.0.0</string>#<string>${VERSION}</string>#" \
    "$SRC/RUST/Acornsoft AVIATOR.app/Contents/Info.plist" > "$APP/Contents/Info.plist"
xattr -cr "$APP"
codesign --force --deep -s - "$APP"
codesign --verify --deep --strict "$APP"
cp "$SRC/packaging/README-Rust.txt" "$WORK/$RS/README.txt"
cp "$SRC/CONTROLS.md" "$SRC/FLIGHT_MANUAL.md" "$WORK/$RS/"

# --- Zip ------------------------------------------------------------------------
mkdir -p dist
rm -f "dist/$PY.zip" "dist/$RS.zip" dist/SHA256SUMS.txt
(cd "$WORK" && ditto -c -k --norsrc --noextattr --keepParent "$PY" "$REPO/dist/$PY.zip")
(cd "$WORK" && ditto -c -k --norsrc --noextattr --keepParent "$RS" "$REPO/dist/$RS.zip")
(cd dist && shasum -a 256 "$PY.zip" "$RS.zip" > SHA256SUMS.txt)
ls -l dist
cat dist/SHA256SUMS.txt
