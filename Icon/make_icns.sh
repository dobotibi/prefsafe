#!/bin/bash
# Builds Resources/AppIcon.icns from Icon/prefsafe.svg (64 px and up) and Icon/prefsafe-small.svg (16 and 32 px).
set -euo pipefail
cd "$(dirname "$0")"
TMP=$(mktemp -d)
# qlmanage paints a white matte behind the SVG, so render each file on white and on black
# and recover the transparency from the difference (unmatte.py).
for n in prefsafe prefsafe-small; do
  sed 's#</defs>#</defs><rect width="1024" height="1024" fill="\#000"/>#' "$n.svg" > "$TMP/$n-k.svg"
  cp "$n.svg" "$TMP/$n-w.svg"
  qlmanage -t -s 1024 -o "$TMP" "$TMP/$n-w.svg" "$TMP/$n-k.svg" >/dev/null
  for v in w k; do sips -s format bmp "$TMP/$n-$v.svg.png" --out "$TMP/$n-$v.bmp" >/dev/null; done
  python3 unmatte.py "$TMP/$n-w.bmp" "$TMP/$n-k.bmp" "$TMP/$n.png"
done
SET="$TMP/AppIcon.iconset"; mkdir "$SET"
big="$TMP/prefsafe.png"; small="$TMP/prefsafe-small.png"
r() { sips -s format png -z "$2" "$2" "$1" --out "$SET/$3" >/dev/null; }
r "$small" 16  icon_16x16.png
r "$small" 32  icon_16x16@2x.png
r "$small" 32  icon_32x32.png
r "$big"   64  icon_32x32@2x.png
r "$big"   128 icon_128x128.png
r "$big"   256 icon_128x128@2x.png
r "$big"   256 icon_256x256.png
r "$big"   512 icon_256x256@2x.png
r "$big"   512 icon_512x512.png
cp "$big" "$SET/icon_512x512@2x.png"
iconutil -c icns "$SET" -o ../Resources/AppIcon.icns
cp "$big" AppIcon-1024.png
rm -rf "$TMP"
echo "Built Resources/AppIcon.icns"
