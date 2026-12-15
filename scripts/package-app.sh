#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
APP_NAME="FastProxyAI"
APP="$DIST/${APP_NAME}.app"
BUNDLE_ID="local.cursorfastproxy"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"

cd "$ROOT"
echo "==> swift build -c release"
swift build -c release

BIN="$ROOT/.build/release/CursorFastProxy"
[[ -x "$BIN" ]] || { echo "missing $BIN" >&2; exit 1; }

echo "==> assemble ${APP_NAME}.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/FastProxyAI"
chmod +x "$APP/Contents/MacOS/FastProxyAI"
cp "$ROOT/Sources/CursorFastProxy/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/CHANGELOG.md" "$APP/Contents/Resources/"
cp "$ROOT/Sources/CursorFastProxy/Resources/Fonts/"*.ttf "$APP/Contents/Resources/"
cp "$ROOT/Sources/CursorFastProxy/Resources/Fonts/"OFL-*.txt "$APP/Contents/Resources/"
cp "$ROOT/Sources/CursorFastProxy/Resources/bootstrap-vps.sh" "$APP/Contents/Resources/bootstrap-vps.sh"
cp "$ROOT/Sources/CursorFastProxy/Resources/teardown-vps.sh" "$APP/Contents/Resources/teardown-vps.sh"
cp "$ROOT/Sources/CursorFastProxy/Resources/nyan.png" "$APP/Contents/Resources/nyan.png"
cp "$ROOT/Sources/CursorFastProxy/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/Resources/bootstrap-vps.sh" "$APP/Contents/Resources/teardown-vps.sh"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"

if command -v codesign >/dev/null 2>&1; then
  echo "==> codesign --sign - (ad-hoc)"
  codesign --force --deep --sign - "$APP"
  codesign --verify --deep --strict "$APP"
fi

echo "Done: $APP"
