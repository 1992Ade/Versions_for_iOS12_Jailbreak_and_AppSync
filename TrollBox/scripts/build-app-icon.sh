#!/bin/bash
# iOS 12 build: compile the app icon into an asset catalog (Assets.car).
# Info.plist names CFBundleIconName = AppIcon; iOS 11–12 then looks the icon
# up in Assets.car and, with no catalog in the bundle, shows a blank icon
# (iOS 15+, where TrollBox is installed by TrollStore, falls back to the
# loose icon-*.png files). actool comes with Xcode on the macOS runner.
#   $1 = Resources dir (icon-*.png)   $2 = staged TrollBox.app
set -euo pipefail
RES="$1"; APP="$2"
command -v xcrun >/dev/null && xcrun --find actool >/dev/null 2>&1 || {
  echo "ERROR: actool not found — the app icon can't be compiled"; exit 1; }
TMP="$(mktemp -d)"; SET="$TMP/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$SET"
printf '{ "info": { "version": 1, "author": "xcode" } }\n' > "$TMP/Assets.xcassets/Contents.json"
# idiom size scale file
entries="
iphone 20x20 2x icon-40.png
iphone 20x20 3x icon-60.png
iphone 29x29 2x icon-29@2x.png
iphone 29x29 3x icon-29@3x.png
iphone 40x40 2x icon-40@2x.png
iphone 40x40 3x icon-40@3x.png
iphone 60x60 2x icon-60@2x.png
iphone 60x60 3x icon-60@3x.png
ipad 20x20 2x icon-40.png
ipad 29x29 1x icon-29.png
ipad 29x29 2x icon-29@2x.png
ipad 40x40 1x icon-40.png
ipad 40x40 2x icon-40@2x.png
ipad 76x76 1x icon-76.png
ipad 76x76 2x icon-76@2x.png
ipad 83.5x83.5 2x icon-83.5@2x.png
ios-marketing 1024x1024 1x icon-1024.png"
{
  echo '{ "images": ['
  first=1
  while read -r idiom size scale file; do
    [ -n "$idiom" ] || continue
    out="${idiom}-${size}@${scale}.png"
    cp -f "$RES/$file" "$SET/$out"
    [ $first = 1 ] || echo ','
    first=0
    printf '  { "idiom": "%s", "size": "%s", "scale": "%s", "filename": "%s" }' "$idiom" "$size" "$scale" "$out"
  done <<< "$entries"
  echo
  echo '], "info": { "version": 1, "author": "xcode" } }'
} > "$SET/Contents.json"
xcrun actool "$TMP/Assets.xcassets" --compile "$APP" \
  --platform iphoneos --minimum-deployment-target 12.0 \
  --target-device iphone --target-device ipad \
  --app-icon AppIcon --output-partial-info-plist "$TMP/partial.plist" \
  --output-format human-readable-text
# Use the icon keys actool wrote (CFBundleIcons with AppIcon60x60 etc.).
/usr/libexec/PlistBuddy -c "Delete :CFBundleIcons" "$APP/Info.plist" || true
/usr/libexec/PlistBuddy -c "Delete :CFBundleIcons~ipad" "$APP/Info.plist" || true
/usr/libexec/PlistBuddy -c "Merge $TMP/partial.plist" "$APP/Info.plist"
[ -f "$APP/Assets.car" ] || { echo "ERROR: actool wrote no Assets.car"; exit 1; }
echo "== App icon =="; ls -la "$APP"/Assets.car "$APP"/AppIcon* 2>/dev/null
/usr/libexec/PlistBuddy -c "Print :CFBundleIcons" "$APP/Info.plist"
rm -rf "$TMP"
