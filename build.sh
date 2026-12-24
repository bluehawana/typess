#!/bin/bash
# Builds build/Typess.app. `./build.sh install` also copies it to /Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP=build/Typess.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Typess "$APP/Contents/MacOS/Typess"
cp Info.plist "$APP/Contents/Info.plist"

# A stable signing identity keeps the microphone and Accessibility grants across rebuilds.
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $APP (signed with ${IDENTITY:-ad-hoc})"

MODEL_DIR="$HOME/Library/Application Support/Typess/models"
MODEL="$MODEL_DIR/ggml-large-v3-turbo-q5_0.bin"
if [ ! -f "$MODEL" ]; then
  mkdir -p "$MODEL_DIR"
  echo "Downloading the speech model (about 550 MB)…"
  curl -L --fail -o "$MODEL.part" \
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin"
  mv "$MODEL.part" "$MODEL"
fi

if [ "${1:-}" = "install" ]; then
  pkill -x Typess 2>/dev/null || true
  rm -rf /Applications/Typess.app
  cp -R "$APP" /Applications/Typess.app
  open /Applications/Typess.app
  echo "Installed and launched /Applications/Typess.app"
fi
