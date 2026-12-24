#!/bin/zsh
# Builds "Aviator.app" (Swift) outside iCloud Drive, in
#   ~/Developer/Builds/Aviator/Aviator.app   (AVIATOR_BUILD_DIR=<dir> to change it)
# with SwiftPM's build folder beside it. Nothing is built in the repo: iCloud
# tags files with extended attributes that codesign refuses, and it makes
# conflict copies ("Aviator 2.app") when a build replaces files it is syncing.
set -euo pipefail

cd "$(dirname "$0")"
BUILD_DIR="${AVIATOR_BUILD_DIR:-$HOME/Developer/Builds/Aviator}"
mkdir -p "$BUILD_DIR"

BUILD_FLAGS=(${=SWIFT_BUILD_FLAGS:-} --scratch-path "$BUILD_DIR/.build")
swift build -c release "${BUILD_FLAGS[@]}"

BIN_DIR="$(swift build -c release --show-bin-path "${BUILD_FLAGS[@]}")"
BIN_PATH="$BIN_DIR/AviatorApp"

if [[ ! -x "$BIN_PATH" ]]; then
    echo "Release binary not found at $BIN_PATH" >&2
    exit 1
fi

APP_NAME="Aviator.app"
VERSION="2.14.0"
BUILD_NUM="5"

WORK="$(mktemp -d)"
APP="$WORK/$APP_NAME"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_PATH" "$APP/Contents/MacOS/AviatorApp"
chmod +x "$APP/Contents/MacOS/AviatorApp"

cp -R "$BIN_DIR/Aviator_AviatorApp.bundle" "$APP/Contents/Resources/"

mkdir -p assets
if [[ ! -f "assets/AppIcon.png" || "Sources/AviatorApp/Snapshot.swift" -nt "assets/AppIcon.png" || "$BIN_PATH" -nt "assets/AppIcon.png" ]]; then
    "$BIN_PATH" --icon "assets/AppIcon.png"
fi

if [[ ! -f "assets/AppIcon.icns" || "assets/AppIcon.png" -nt "assets/AppIcon.icns" ]]; then
    ICONSET="$WORK/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for sz in 16 32 128 256 512; do
        sips -s format png -z "$sz" "$sz" "assets/AppIcon.png" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
        sz2=$((sz * 2))
        sips -s format png -z "$sz2" "$sz2" "assets/AppIcon.png" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "assets/AppIcon.icns"
fi
cp "assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>AviatorApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>uk.co.redbreva.aviator</string>
    <key>CFBundleDisplayName</key>
    <string>Aviator</string>
    <key>CFBundleName</key>
    <string>Aviator</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.simulation-games</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Fly a Spitfire Mk II over Acornsville and repel an alien invasion in Geoff Crammond's 1983 BBC Micro classic.</string>
    <key>GCSupportedGameControllers</key>
    <array>
        <dict>
            <key>ProfileName</key>
            <string>ExtendedGamepad</string>
        </dict>
    </array>
    <key>GCSupportsControllerUserInteraction</key>
    <true/>
</dict>
</plist>
PLIST

printf 'APPL????' > "$APP/Contents/PkgInfo"
xattr -cr "$APP"
codesign --force --deep -s - "$APP"
codesign --verify --deep --strict "$APP"

rm -rf "$BUILD_DIR/$APP_NAME"
ditto --norsrc --noextattr "$APP" "$BUILD_DIR/$APP_NAME"
rm -rf "$WORK"

echo "Built $BUILD_DIR/$APP_NAME"
