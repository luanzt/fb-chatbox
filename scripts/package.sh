#!/usr/bin/env bash
#
# Build ChatBox.app + a distributable .dmg.
#
#   scripts/package.sh [version]
#
# version defaults to the latest git tag (or 0.0.0); a leading "v" is stripped.
#
# Output: build/ChatBox.app and build/ChatBox-<version>.dmg (drag the app
# into Applications).
#
# Signing: the stable self-signed identity "$FBCHAT_SIGN_IDENTITY" (default
# mTerm's "mTerm Self-Signed") keeps macOS's grants (notifications, camera,
# microphone, Downloads) across updates; without it the build is ad-hoc signed
# and macOS re-prompts after every update. Not notarized either way: the first
# manual install needs right-click ▸ Open.
set -euo pipefail

APP_NAME="ChatBox"
PRODUCT="FBChat"
# Unchanged since the first build: WebKit's cookies (the Facebook login) and
# macOS's permission grants are keyed by it.
BUNDLE_ID="dev.luan.fbchat"
MIN_MACOS="15.0"
SPARKLE_FEED_URL="https://raw.githubusercontent.com/luanzt/fb-chatbox/main/appcast.xml"
SPARKLE_PUBLIC_KEY="EGl6LvTF755c3zV2VcyG0spyqsuKxoZl2lrYaasf+p0="

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="${1:-$(git describe --tags --abbrev=0 2>/dev/null || echo 0.0.0)}"
VERSION="${VERSION#v}"

BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"
DMG="$BUILD_DIR/$APP_NAME-$VERSION.dmg"

echo "==> Building $APP_NAME $VERSION (release)"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
BIN="$BIN_DIR/$PRODUCT"
SPARKLE_FRAMEWORK="$BIN_DIR/Sparkle.framework"
[ -x "$BIN" ] || { echo "error: binary not found at $BIN" >&2; exit 1; }
[ -d "$SPARKLE_FRAMEWORK" ] || {
    echo "error: Sparkle.framework not found at $SPARKLE_FRAMEWORK" >&2
    exit 1
}

echo "==> Assembling $APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
ditto "$SPARKLE_FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/$APP_NAME"
# PageScripts loads the page script and theme from here.
cp -R "$ROOT/Resources/inject" "$APP/Contents/Resources/inject"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.social-networking</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSCameraUsageDescription</key><string>ChatBox uses the camera for video calls.</string>
    <key>NSMicrophoneUsageDescription</key><string>ChatBox uses the microphone for calls and voice messages.</string>
    <key>NSHumanReadableCopyright</key><string>Unofficial. Not affiliated with Meta.</string>
    <key>SUFeedURL</key><string>$SPARKLE_FEED_URL</string>
    <key>SUPublicEDKey</key><string>$SPARKLE_PUBLIC_KEY</string>
    <key>SUEnableAutomaticChecks</key><true/>
    <key>SUScheduledCheckInterval</key><integer>86400</integer>
</dict>
</plist>
PLIST

echo "==> Code-signing"
# No --deep: Sparkle's nested helpers keep the signatures they ship with.
SIGN_IDENTITY="${FBCHAT_SIGN_IDENTITY:-mTerm Self-Signed}"
if security find-identity -v -p codesigning 2>/dev/null | grep -qF "\"$SIGN_IDENTITY\""; then
    echo "    using stable identity: $SIGN_IDENTITY"
    codesign --force --sign "$SIGN_IDENTITY" "$APP"
else
    echo "    WARNING: signing identity '$SIGN_IDENTITY' not found; using ad-hoc." >&2
    echo "    macOS will re-prompt for permissions after every update." >&2
    codesign --force --sign - "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> Building $(basename "$DMG")"
STAGE="$BUILD_DIR/dmg-stage"
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" \
    -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

echo
echo "Done: $DMG"
