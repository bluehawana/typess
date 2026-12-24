#!/bin/bash
# End-to-end check of the installed Mac app. See scripts/live-test.swift.
#   scripts/live-test.sh "Sentence to speak" [voice]
set -euo pipefail
cd "$(dirname "$0")/.."
APP=build/LiveTest.app
mkdir -p "$APP/Contents/MacOS"
swiftc -O -o "$APP/Contents/MacOS/LiveTest" scripts/live-test.swift
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.typess.livetest</string>
<key>CFBundleExecutable</key><string>LiveTest</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
DIR=$(mktemp -d)
/usr/bin/open -n "$APP" --env TYPESS_TEST_DIR="$DIR"
for _ in $(seq 1 40); do [ -e "$DIR/ready" ] || [ -e "$DIR/result" ] && break; sleep 0.25; done
if [ -e "$DIR/ready" ]; then
  "$APP/Contents/MacOS/LiveTest" press "$@"
  touch "$DIR/released"
  for _ in $(seq 1 80); do [ -e "$DIR/result" ] && break; sleep 0.25; done
fi
echo "spoken: $1"
cat "$DIR/result" 2>/dev/null || echo "no result: the test window did not report"
pkill -x LiveTest 2>/dev/null || true
rm -rf "$DIR"
