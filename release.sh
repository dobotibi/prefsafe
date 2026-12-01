#!/bin/bash
# Builds Prefsafe.app and packs it for a GitHub release: ./release.sh  ->  dist/Prefsafe-<version>.zip
set -euo pipefail
cd "$(dirname "$0")"
Tests/run.sh
./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
mkdir -p dist
rm -f "dist/Prefsafe-$VERSION.zip"
ditto -c -k --sequesterRsrc --keepParent Prefsafe.app "dist/Prefsafe-$VERSION.zip"
echo "Release file: $(pwd)/dist/Prefsafe-$VERSION.zip"
