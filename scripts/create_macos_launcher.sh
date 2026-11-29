#!/usr/bin/env bash
set -euo pipefail

# Creates ~/Applications/Balatro Modded.app so macOS users can launch
# Lovely-injected Balatro cleanly from Spotlight, Raycast, or Dock with no Terminal window.

BALATRO_DIR="${1:-$HOME/Library/Application Support/Steam/steamapps/common/Balatro}"
APP_DIR="$HOME/Applications/Balatro Modded.app"

if [[ ! -d "$BALATRO_DIR/Balatro.app" ]]; then
    echo "[launcher] ERROR: Balatro.app not found inside: $BALATRO_DIR" >&2
    exit 1
fi

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

# Copy Balatro's native icon if available
ICON_SRC=$(find "$BALATRO_DIR/Balatro.app/Contents/Resources" -maxdepth 1 -name "*.icns" | head -n 1 || true)
if [[ -n "$ICON_SRC" && -f "$ICON_SRC" ]]; then
    cp "$ICON_SRC" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>launch</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.balatro-modded</string>
    <key>CFBundleName</key>
    <string>Balatro Modded</string>
    <key>CFBundleDisplayName</key>
    <string>Balatro Modded</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
</dict>
</plist>
PLIST

cat > "$APP_DIR/Contents/MacOS/launch" <<EOF
#!/bin/bash
set -e

BALATRO_DIR="$BALATRO_DIR"

# Ensure Steam is running in background for Cloud saves & Steam Achievements
if ! pgrep -x "steam_osx" >/dev/null 2>&1; then
  open -g -a Steam 2>/dev/null || true
  sleep 2
fi

cd "\$BALATRO_DIR"
export DYLD_INSERT_LIBRARIES="\$BALATRO_DIR/liblovely.dylib"
exec "\$BALATRO_DIR/Balatro.app/Contents/MacOS/love" "\$@"
EOF

chmod +x "$APP_DIR/Contents/MacOS/launch"
touch "$APP_DIR"

# Ad-hoc sign to avoid Gatekeeper warnings on Apple Silicon
if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
fi

echo "[launcher] Created: $APP_DIR"
