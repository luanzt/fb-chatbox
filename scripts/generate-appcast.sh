#!/usr/bin/env bash
#
# Sign a packaged ChatBox DMG with Sparkle's EdDSA key and generate its
# appcast. Sparkle's tool reads the private key from the macOS Keychain
# (account fbchat-ed25519).
#
#   scripts/generate-appcast.sh <version> [output]
#
# Writes build/appcast.xml by default, so the release can be published before
# the live appcast at the repository root is replaced and pushed.
set -euo pipefail

APP_NAME="ChatBox"
REPOSITORY="luanzt/fb-chatbox"
SPARKLE_KEY_ACCOUNT="fbchat-ed25519"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="${1:-}"
VERSION="${VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "usage: $0 <MAJOR.MINOR.PATCH> [output]" >&2
    exit 2
fi

DMG="$ROOT/build/$APP_NAME-$VERSION.dmg"
OUTPUT="${2:-$ROOT/build/appcast.xml}"
[[ "$OUTPUT" == /* ]] || OUTPUT="$ROOT/$OUTPUT"

GENERATE_APPCAST="$ROOT/.build/artifacts/sparkle/Sparkle/bin/generate_appcast"
SIGN_UPDATE="$ROOT/.build/artifacts/sparkle/Sparkle/bin/sign_update"

[ -f "$DMG" ] || { echo "error: package first; missing $DMG" >&2; exit 1; }
[ -x "$GENERATE_APPCAST" ] && [ -x "$SIGN_UPDATE" ] || {
    echo "error: Sparkle tools not found; run swift build -c release first" >&2
    exit 1
}

ARCHIVES_DIR="$(mktemp -d "${TMPDIR:-/tmp}/chatbox-appcast.XXXXXX")"
trap 'rm -rf "$ARCHIVES_DIR"' EXIT
ditto "$DMG" "$ARCHIVES_DIR/$(basename "$DMG")"
mkdir -p "$(dirname "$OUTPUT")"
rm -f "$OUTPUT"

echo "==> Signing $(basename "$DMG") and generating appcast"
"$GENERATE_APPCAST" \
    --account "$SPARKLE_KEY_ACCOUNT" \
    --download-url-prefix "https://github.com/$REPOSITORY/releases/download/v$VERSION/" \
    --link "https://github.com/$REPOSITORY/releases/tag/v$VERSION" \
    --versions "$VERSION" \
    --maximum-versions 1 \
    -o "$OUTPUT" \
    "$ARCHIVES_DIR"

xmllint --noout "$OUTPUT"
SIGNATURE="$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' "$OUTPUT" | head -1)"
[ -n "$SIGNATURE" ] || { echo "error: generated appcast has no EdDSA signature" >&2; exit 1; }
"$SIGN_UPDATE" --account "$SPARKLE_KEY_ACCOUNT" --verify "$DMG" "$SIGNATURE"

echo "Done: $OUTPUT"
