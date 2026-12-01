#!/bin/bash
# Builds the app: ./build.sh  ->  "Prefsafe.app"
set -euo pipefail
cd "$(dirname "$0")"
APP="Prefsafe.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Some Command Line Tools versions ship a duplicate Swift modulemap; an overlay hides it.
MM=/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap
EXTRA=()
if [ -f "$MM" ] && [ -f "$(dirname "$MM")/bridging.modulemap" ]; then
  TMP=$(mktemp -d); : > "$TMP/empty.modulemap"
  cat > "$TMP/overlay.yaml" <<YAML
{ "version": 0, "roots": [ { "type": "file", "name": "$MM", "external-contents": "$TMP/empty.modulemap" } ] }
YAML
  EXTRA=(-Xcc -ivfsoverlay -Xcc "$TMP/overlay.yaml")
fi
swiftc -O ${EXTRA[@]+"${EXTRA[@]}"} -parse-as-library -target "$(uname -m)-apple-macos14.0" \
  Sources/*.swift -o "$APP/Contents/MacOS/Prefsafe"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "Built: $(pwd)/$APP"
