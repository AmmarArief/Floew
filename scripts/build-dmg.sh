#!/usr/bin/env bash
set -euo pipefail

# build-dmg.sh — produces a universal (arm64 + x86_64) FastLaunch DMG at dist/.
#
# By default builds an ad-hoc signed local DMG (SKIP_NOTARY=1).
# To build a Developer ID-signed & notarized release DMG, set:
#   DEVELOPER_ID="Developer ID Application: ..." \
#   TEAM_ID="<YOUR_TEAM_ID>" \
#   NOTARY_PROFILE="<keychain-profile>" \
#   SKIP_NOTARY=0 ./scripts/build-dmg.sh 1.0.0
#
# Usage:
#   ./scripts/build-dmg.sh 1.0.0

VERSION="${1:-1.0.0}"
PROJECT="FastLaunchApp/FastLaunchApp.xcodeproj"
SCHEME="FastLaunch"
BUILD_DIR="build"
DIST_DIR="dist"
STAGE_DIR="$DIST_DIR/dmg-contents"
APP_NAME="FastLaunch.app"
DMG_NAME="FastLaunch-${VERSION}.dmg"
DMG_RW="$DIST_DIR/FastLaunch-${VERSION}-rw.dmg"
VOLUME_NAME="FastLaunch ${VERSION}"

ICON_ICNS="$DIST_DIR/FastLaunch.icns"
BG_TIFF="dmg/background.tiff"

DEVELOPER_ID="${DEVELOPER_ID:-}"
TEAM_ID="${TEAM_ID:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-fastlaunch-notary}"
if [[ -n "$DEVELOPER_ID" ]]; then
    SKIP_NOTARY="${SKIP_NOTARY:-0}"
else
    SKIP_NOTARY="${SKIP_NOTARY:-1}"
fi

if [[ -z "${DEVELOPER_DIR:-}" && -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

echo "==> Cleaning previous build artifacts…"
rm -rf "$BUILD_DIR" "$STAGE_DIR" "$DIST_DIR/$APP_NAME" "$DIST_DIR/$DMG_NAME" "$DMG_RW"
mkdir -p "$DIST_DIR"

if [[ ! -f "$ICON_ICNS" && -f "scripts/generate-icon.py" ]]; then
    echo "==> Generating FastLaunch.icns…"
    python3 scripts/generate-icon.py >/dev/null
fi

if [[ "$SKIP_NOTARY" == "1" ]]; then
    echo "==> SKIP_NOTARY=1 — ad-hoc signing (Apple notary skipped)"
    SIGN_IDENTITY="-"
    EXTRA_SIGN_FLAGS=""
else
    echo "==> Developer ID signing ($DEVELOPER_ID)"
    SIGN_IDENTITY="$DEVELOPER_ID"
    EXTRA_SIGN_FLAGS="--timestamp --options=runtime"
fi

echo "==> Building universal Release binary (arm64 + x86_64)…"
xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -derivedDataPath "$BUILD_DIR" \
    MARKETING_VERSION="$VERSION" \
    CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
    CODE_SIGN_STYLE=Manual \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    OTHER_CODE_SIGN_FLAGS="$EXTRA_SIGN_FLAGS" \
    ARCHS="arm64 x86_64" \
    VALID_ARCHS="arm64 x86_64" \
    ONLY_ACTIVE_ARCH=NO \
    SWIFT_OPTIMIZATION_LEVEL=-Onone \
    build >/dev/null

SRC_APP="$BUILD_DIR/Build/Products/Release/$APP_NAME"
if [[ ! -d "$SRC_APP" ]]; then
    echo "ERROR: build did not produce $SRC_APP" >&2
    exit 1
fi

echo "==> Staging DMG contents…"
mkdir -p "$STAGE_DIR"
cp -R "$SRC_APP" "$STAGE_DIR/$APP_NAME"
cp -R "$SRC_APP" "$DIST_DIR/$APP_NAME"
ln -s /Applications "$STAGE_DIR/Applications"

if [[ -f "$BG_TIFF" ]]; then
    mkdir -p "$STAGE_DIR/.background"
    cp "$BG_TIFF" "$STAGE_DIR/.background/background.tiff"
else
    echo "WARN: $BG_TIFF not found — DMG will use Finder default (no background)." >&2
fi
if [[ -f "$ICON_ICNS" ]]; then
    cp "$ICON_ICNS" "$STAGE_DIR/.VolumeIcon.icns"
fi

STAGE_BYTES=$(du -sk "$STAGE_DIR" | awk '{print $1}')
DMG_KB=$(( STAGE_BYTES + STAGE_BYTES / 3 + 2048 ))
echo "==> Creating intermediate R/W DMG (~${DMG_KB}K)…"
hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$STAGE_DIR" \
    -fs HFS+ \
    -format UDRW \
    -size "${DMG_KB}k" \
    -ov \
    "$DMG_RW" >/dev/null

echo "==> Mounting R/W DMG to apply Finder layout…"
MOUNT_OUT=$(hdiutil attach "$DMG_RW" -readwrite -noverify -noautoopen)
MOUNT_DIR=$(echo "$MOUNT_OUT" | grep "/Volumes/" | awk '{for (i=3; i<=NF; i++) printf "%s ", $i; print ""}' | sed 's/ *$//' | head -1)
if [[ -z "$MOUNT_DIR" || ! -d "$MOUNT_DIR" ]]; then
    echo "ERROR: could not determine mount point from hdiutil output:" >&2
    echo "$MOUNT_OUT" >&2
    exit 1
fi
echo "    mounted at: $MOUNT_DIR"

if [[ -d "$MOUNT_DIR/.background" ]]; then
    SetFile -a V "$MOUNT_DIR/.background" 2>/dev/null || true
fi
if [[ -f "$MOUNT_DIR/.VolumeIcon.icns" ]]; then
    SetFile -a VC "$MOUNT_DIR/.VolumeIcon.icns" 2>/dev/null || true
    SetFile -a C "$MOUNT_DIR" 2>/dev/null || true
fi

echo "==> Applying Finder layout…"
osascript <<EOF || true
tell application "Finder"
    tell disk "$VOLUME_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {400, 200, 1060, 620}
        set viewOpts to the icon view options of container window
        set arrangement of viewOpts to not arranged
        set icon size of viewOpts to 128
        set text size of viewOpts to 13
        set label position of viewOpts to bottom
        try
            set background picture of viewOpts to file ".background:background.tiff"
        end try
        set position of item "$APP_NAME" of container window to {164, 200}
        set position of item "Applications" of container window to {497, 200}
        close
        open
        update without registering applications
        delay 2
    end tell
end tell
EOF

sync

echo "==> Detaching R/W DMG…"
for attempt in 1 2 3 4 5; do
    if hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1; then
        break
    fi
    sleep 1
    [[ $attempt -eq 5 ]] && hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true
done

echo "==> Converting to compressed read-only DMG (ULFO/LZFSE)…"
hdiutil convert "$DMG_RW" \
    -format ULFO \
    -o "$DIST_DIR/$DMG_NAME" >/dev/null
rm -f "$DMG_RW"

hdiutil verify "$DIST_DIR/$DMG_NAME" >/dev/null

if [[ "$SKIP_NOTARY" == "0" ]]; then
    echo "==> Signing DMG with Developer ID…"
    codesign --force --sign "$DEVELOPER_ID" --timestamp "$DIST_DIR/$DMG_NAME"

    echo "==> Submitting DMG to Apple notary service…"
    xcrun notarytool submit "$DIST_DIR/$DMG_NAME" \
        --keychain-profile "$NOTARY_PROFILE" \
        --wait

    echo "==> Stapling notary ticket to DMG…"
    xcrun stapler staple "$DIST_DIR/$DMG_NAME"

    echo "==> Verifying Gatekeeper acceptance…"
    spctl --assess --type open --context context:primary-signature \
        --verbose=4 "$DIST_DIR/$DMG_NAME"
else
    echo "==> SKIP_NOTARY=1 — ad-hoc signing DMG, skipping notary submission"
    codesign --force --sign "-" "$DIST_DIR/$DMG_NAME"
fi

rm -rf "$STAGE_DIR"

echo
echo "==> Done."
echo "    $DIST_DIR/$APP_NAME"
echo "    $DIST_DIR/$DMG_NAME"
du -h "$DIST_DIR/$DMG_NAME"
