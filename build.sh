#!/bin/bash
# Builds build/Folio.app (release, universal arm64 + x86_64). Needs only the Xcode Command Line Tools.
#   ./build.sh                 local build
#   VERSION=1.2.0 ./build.sh   also stamps the version and writes dist/Folio-1.2.0.zip + .sha256
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${VERSION:-}"

# Command Line Tools can't build multi-arch in one go, so build each slice and lipo them.
swift build -c release --arch arm64 --scratch-path .build/arm64 & arm=$!
swift build -c release --arch x86_64 --scratch-path .build/x86_64 & intel=$!
wait $arm; wait $intel

APP=build/Folio.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create .build/arm64/release/Folio .build/x86_64/release/Folio -output "$APP/Contents/MacOS/Folio"
cp Info.plist "$APP/Contents/"
cp AppIcon.icns "$APP/Contents/Resources/"   # redraw with: swift scripts/icon.swift
if [ -n "$VERSION" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" \
        -c "Set :CFBundleVersion $(git rev-list --count HEAD)" "$APP/Contents/Info.plist"
fi
codesign --force --sign - "$APP"
"$APP/Contents/MacOS/Folio" --selftest
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Folio"))"

if [ -n "$VERSION" ]; then
    mkdir -p dist
    ZIP="dist/Folio-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"   # ditto keeps the bundle's signature and metadata intact
    (cd dist && shasum -a 256 "Folio-$VERSION.zip" > "Folio-$VERSION.zip.sha256")
    echo "Packaged $ZIP"
fi
