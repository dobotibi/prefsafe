#!/bin/bash
# Tests the core logic on a throwaway home folder and system root (real files are never touched, no password needed).
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
MM=/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap
EXTRA=()
if [ -f "$MM" ] && [ -f "$(dirname "$MM")/bridging.modulemap" ]; then
  : > "$TMP/empty.modulemap"
  echo "{ \"version\": 0, \"roots\": [ { \"type\": \"file\", \"name\": \"$MM\", \"external-contents\": \"$TMP/empty.modulemap\" } ] }" > "$TMP/overlay.yaml"
  EXTRA=(-Xcc -ivfsoverlay -Xcc "$TMP/overlay.yaml")
fi
swiftc ${EXTRA[@]+"${EXTRA[@]}"} Sources/Core.swift Tests/main.swift -o "$TMP/test"
mkdir "$TMP/home" "$TMP/sysroot"
ADOBE_SBT_HOME="$TMP/home" ADOBE_SBT_SYSTEM_ROOT="$TMP/sysroot" "$TMP/test"
rm -rf "$TMP"
