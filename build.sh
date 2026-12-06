#!/bin/bash
# Build Shwe Mount.app (arm64 only) and optionally install it.
#   ./build.sh            → builds ./ShweMount.app
#   ./build.sh install    → also copies the app to /Applications and the CLI to /opt/homebrew/bin (or ~/bin)
set -e
cd "$(dirname "$0")"
APP="Shwe Mount.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "→ compiling (arm64, -Osize)…"
xcrun swiftc -Osize -target arm64-apple-macos13.0 main.swift -o "$APP/Contents/MacOS/ShweMount"
strip -x "$APP/Contents/MacOS/ShweMount" 2>/dev/null || true
cp shwemount "$APP/Contents/Resources/shwemount"; chmod +x "$APP/Contents/Resources/shwemount"
cp shwe-askpass "$APP/Contents/Resources/shwe-askpass"; chmod +x "$APP/Contents/Resources/shwe-askpass"
cp setup.sh "$APP/Contents/Resources/setup.sh"; chmod +x "$APP/Contents/Resources/setup.sh"
[ -d AppIcon.iconset ] && iconutil -c icns AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Shwe Mount</string>
  <key>CFBundleDisplayName</key><string>Shwe Mount</string>
  <key>CFBundleIdentifier</key><string>com.shwe.mount</string>
  <key>CFBundleExecutable</key><string>ShweMount</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.5</string>
  <key>CFBundleVersion</key><string>7</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSArchitecturePriority</key><array><string>arm64</string></array>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>Shwe Mount</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "✓ built: $(pwd)/$APP  ($(du -sh "$APP" | cut -f1))"

if [ "${1:-}" = "install" ]; then
  rm -rf "/Applications/$APP"; cp -R "$APP" /Applications/
  BIN=/opt/homebrew/bin; [ -w "$BIN" ] || { BIN="$HOME/bin"; mkdir -p "$BIN"; }
  cp shwemount "$BIN/shwemount"; chmod +x "$BIN/shwemount"
  xattr -dr com.apple.quarantine "/Applications/$APP" 2>/dev/null || true
  echo "✓ installed /Applications/$APP and $BIN/shwemount"
  open "/Applications/$APP"
fi
