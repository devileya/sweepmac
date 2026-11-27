#!/bin/sh
# Builds SweepMac for Apple silicon and Intel and packages it as SweepMac.app next to this script.
# VERSION=1.2.0 ./build-app.sh sets the version shown in Finder (default 1.0.0).
set -e
cd "$(dirname "$0")"
VERSION="${VERSION:-1.0.0}"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/SweepMac"
APP=SweepMac.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SweepMac"
# App icon, drawn by the app itself.
rm -rf .build/AppIcon.iconset
"$BIN" --write-icon .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>SweepMac</string>
  <key>CFBundleDisplayName</key><string>SweepMac</string>
  <key>CFBundleIdentifier</key><string>local.sweepmac.app</string>
  <key>CFBundleExecutable</key><string>SweepMac</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP ($VERSION)"
