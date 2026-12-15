#!/usr/bin/env bash
# Shareable .app. Builds outside the home directory so the binary
# does not contain a personal path.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d /tmp/fastproxy.XXXXXXXX)"
mkdir -p "$STAGE"
rsync -a --exclude .git --exclude .build --exclude dist --exclude .swiftpm "$ROOT/" "$STAGE/"
(
  cd "$STAGE"
  ./scripts/package-app.sh
)
BIN="$STAGE/dist/FastProxyAI.app/Contents/MacOS/FastProxyAI"
if strings "$BIN" | grep '/Users/'; then
  echo "binary contains a home path" >&2
  exit 1
fi
rm -rf "$ROOT/dist"
mkdir -p "$ROOT/dist"
ditto "$STAGE/dist/FastProxyAI.app" "$ROOT/dist/FastProxyAI.app"
echo "Done: $ROOT/dist/FastProxyAI.app"
ditto -c -k --norsrc --noextattr --keepParent "$ROOT/dist/FastProxyAI.app" "$ROOT/dist/FastProxyAI-$(uname -m).zip"
