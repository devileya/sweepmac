#!/bin/sh
# Wraps SweepMac.app in a disk image with a shortcut to Applications, so people can drag it in.
# Usage: ./make-dmg.sh 1.0.0   (run after build-app.sh)
set -e
cd "$(dirname "$0")"
VERSION="${1:-1.0.0}"
STAGE="$(mktemp -d)/SweepMac"
mkdir -p "$STAGE" dist
cp -R SweepMac.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "dist/SweepMac-$VERSION.dmg"
hdiutil create -volname "SweepMac $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "dist/SweepMac-$VERSION.dmg" >/dev/null
rm -rf "$(dirname "$STAGE")"
echo "Built dist/SweepMac-$VERSION.dmg"
