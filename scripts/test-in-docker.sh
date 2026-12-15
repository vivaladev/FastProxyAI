#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "==> swift tests"
docker run --rm \
  -v "$ROOT":/src \
  -w /tmp \
  -e HOME=/tmp/testhome \
  -e CURSOR_FAST_PROXY_DOCKER=1 \
  swift:6.0-jammy \
  bash -c '
set -euo pipefail
mkdir -p /tmp/testhome /tmp/cfp/Sources /tmp/cfp/Tests
cp -R /src/Sources/CursorFastProxyCore /tmp/cfp/Sources/
cp -R /src/Tests/CursorFastProxyCoreTests /tmp/cfp/Tests/
cp /src/VERSION /tmp/cfp/VERSION
cat > /tmp/cfp/Package.swift << "EOF"
// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "CursorFastProxy",
    targets: [
        .target(name: "CursorFastProxyCore", path: "Sources/CursorFastProxyCore"),
        .executableTarget(
            name: "CursorFastProxyTests",
            dependencies: ["CursorFastProxyCore"],
            path: "Tests/CursorFastProxyCoreTests"
        ),
    ]
)
EOF
cd /tmp/cfp
swift build --product CursorFastProxyTests
.build/debug/CursorFastProxyTests
'

echo "==> vps bootstrap"
docker run --rm \
  -v "$ROOT":/src \
  -w /src \
  -e CURSOR_FAST_PROXY_DOCKER=1 \
  ubuntu:24.04 \
  bash scripts/test-bootstrap.sh && bash scripts/test-teardown.sh
