#!/bin/zsh
#
# build-testing.sh — produces a side-by-side `Floew-testing.app` for
# manual smoke testing without disturbing your installed `Floew.app`.
#
# Usage:
#     ./scripts/build-testing.sh         # build only
#     ./scripts/build-testing.sh --run   # build then `open dist/Floew-testing.app`

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ -z "${DEVELOPER_DIR:-}" && -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

DERIVED="build/testing"
PRODUCT_NAME="Floew-testing"
BUNDLE_ID="com.ammar.Floew.testing"
DEST_DIR="dist"
DEST_APP="$DEST_DIR/$PRODUCT_NAME.app"

echo "Building $PRODUCT_NAME (bundle ID: $BUNDLE_ID)"
xcodebuild \
    -project FloewApp/FloewApp.xcodeproj \
    -scheme Floew \
    -configuration Debug \
    -derivedDataPath "$DERIVED" \
    PRODUCT_NAME="$PRODUCT_NAME" \
    PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_ALLOWED=NO \
    build \
    | tail -25

BUILT_APP="$DERIVED/Build/Products/Debug/$PRODUCT_NAME.app"
if [[ ! -d "$BUILT_APP" ]]; then
    echo ""
    echo "ERROR: build product not found at $BUILT_APP"
    exit 1
fi

mkdir -p "$DEST_DIR"
rm -rf "$DEST_APP"
cp -R "$BUILT_APP" "$DEST_APP"

echo ""
echo "Built : $ROOT/$DEST_APP"
echo "  Bundle ID         : $BUNDLE_ID"
echo "  Support directory : ~/Library/Application Support/Floew-testing/"
echo ""

if [[ "${1:-}" == "--run" ]]; then
    killall Floew 2>/dev/null || true
    open "$DEST_APP"
    echo "Launched. First run grants AX as 'Floew-testing' (fresh TCC entry)."
fi
