#!/bin/bash
# Builds FireGecko-iOS12-Test.ipa: Gecko (built for iOS 12) + GeckoView + the
# helper extension + a one-page test app, for a jailbroken iOS 12 device with
# AppSync Unified. Needs Xcode 16 and the iOS 12 Gecko dist in engine/.
#
# GeckoView's Swift layer uses Swift concurrency, which Swift only allows from
# iOS 13. This test compiles it for iOS 13, embeds the back-deployed concurrency
# runtime and lowers the declared minimum to 12.0, to find out whether that runs
# on iOS 12 or whether GeckoView must be rewritten without async/await.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
TEST_DIR="$ROOT_DIR/tools/firegecko/ios12-test"
BUILD_DIR="$ROOT_DIR/build/ios12-test"
GECKO_SRC="$ROOT_DIR/engine/firefox"
GECKO_DIST="$GECKO_SRC/obj-aarch64-apple-ios/dist"
APP_NAME="FireGeckoTest"
BUNDLE_ID="com.1992ade.firegecko.ios12test"
HELPER="Reynard Helper.appex"
SWIFT_TARGET="arm64-apple-ios13.0"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "== GeckoView.framework + helper (iOS 13 Swift)"
cat > "$BUILD_DIR/ios13.xcconfig" <<XCCONFIG
#include "$ROOT_DIR/browser/Configuration/Reynard.xcconfig"
IPHONEOS_DEPLOYMENT_TARGET = 13.0
XCCONFIG
xcodebuild build \
	-project "$ROOT_DIR/browser/Reynard.xcodeproj" \
	-target GeckoView \
	-target "Reynard Helper" \
	-sdk iphoneos \
	-arch arm64 \
	-configuration Release \
	-xcconfig "$BUILD_DIR/ios13.xcconfig" \
	SYMROOT="$BUILD_DIR/xcode" \
	IPHONEOS_DEPLOYMENT_TARGET=13.0 \
	CODE_SIGNING_ALLOWED=NO \
	CODE_SIGNING_REQUIRED=NO \
	CODE_SIGN_IDENTITY="" \
	| grep -E "error:|\*\* BUILD" || true
PRODUCTS="$BUILD_DIR/xcode/Release-iphoneos"
[ -d "$PRODUCTS/GeckoView.framework" ] || { echo "GeckoView.framework did not build"; exit 1; }

APP="$BUILD_DIR/Payload/$APP_NAME.app"
mkdir -p "$APP/Frameworks" "$APP/PlugIns"

echo "== Test app"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos swiftc \
	-target "$SWIFT_TARGET" -sdk "$SDK" -O -module-name "$APP_NAME" \
	-F "$PRODUCTS" -framework GeckoView \
	-import-objc-header "$TEST_DIR/Bridging.h" \
	-I "$GECKO_DIST/include" -I "$GECKO_DIST/include/GeckoView" \
	-I "$ROOT_DIR/browser/GeckoView" -I "$ROOT_DIR/browser/GeckoView/Runtime" \
	-I "$ROOT_DIR/browser/GeckoView/Support" -I "$ROOT_DIR/browser/Helper" \
	-I "$ROOT_DIR/browser/Reynard/Bridging" -I "$ROOT_DIR/browser/Reynard/JIT" \
	-I "$ROOT_DIR/browser/Reynard/JIT/RPPairing" -I "$ROOT_DIR/browser/Reynard/Shared" \
	-L "$GECKO_DIST/bin" "$GECKO_DIST/bin/XUL" \
	-lmozglue -lnss3 -lfreebl3 -lsoftokn3 -llgpllibs -lmozavcodec -lmozavutil -lgkcodecs \
	-Xlinker -rpath -Xlinker @executable_path/Frameworks \
	-Xlinker -rpath -Xlinker @executable_path/Frameworks/GeckoView.framework \
	"$TEST_DIR/main.swift" -o "$APP/$APP_NAME"

cp "$TEST_DIR/Info.plist" "$APP/Info.plist"
xcrun ibtool --compile "$APP/LaunchScreen.storyboardc" "$TEST_DIR/LaunchScreen.storyboard" \
	--minimum-deployment-target 12.0

cp -R "$PRODUCTS/GeckoView.framework" "$APP/Frameworks/"
cp -R "$PRODUCTS/$HELPER" "$APP/PlugIns/"

# Gecko binaries and resources, as Reynard's Copy Gecko Stuff phase does.
GECKO_DIST="$GECKO_DIST" GECKO_SRC="$GECKO_SRC" TARGET_BUILD_DIR="$BUILD_DIR/Payload" \
	WRAPPER_NAME="$APP_NAME.app" CODE_SIGNING_ALLOWED=NO \
	sh "$ROOT_DIR/browser/Scripts/AddGecko.sh" > /dev/null

# Back-deployed Swift concurrency runtime (iOS < 15).
CONCURRENCY="$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift-5.5/iphoneos/libswift_Concurrency.dylib"
cp "$CONCURRENCY" "$APP/Frameworks/"

PB=/usr/libexec/PlistBuddy
$PB -c "Set :CFBundleIdentifier $BUNDLE_ID.Helper" "$APP/PlugIns/$HELPER/Info.plist"
# com.apple.ar.viewer only exists from iOS 13: installd refuses the helper on
# iOS 12. Share extensions exist on every version; FALSEPREDICATE keeps it out
# of the share sheet, and Gecko launches it by identifier as before.
$PB -c "Set :NSExtension:NSExtensionPointIdentifier com.apple.share-services" "$APP/PlugIns/$HELPER/Info.plist"
for plist in "$APP/PlugIns/$HELPER/Info.plist" "$APP/Frameworks/GeckoView.framework/Info.plist"; do
	$PB -c "Set :MinimumOSVersion 12.0" "$plist" 2>/dev/null || $PB -c "Add :MinimumOSVersion string 12.0" "$plist"
done

# Declare iOS 12 as minimum in every Mach-O built for 13 (vtool), then sign.
HELPER_EXEC="$($PB -c 'Print :CFBundleExecutable' "$APP/PlugIns/$HELPER/Info.plist")"
for binary in "$APP/$APP_NAME" "$APP/Frameworks/GeckoView.framework/GeckoView" \
	"$APP/PlugIns/$HELPER/$HELPER_EXEC" "$APP/Frameworks/libswift_Concurrency.dylib"; do
	echo "minos before: $binary: $(xcrun vtool -show-build "$binary" 2>/dev/null | awk '/minos/ {print $2}' | head -1)"
	xcrun vtool -set-build-version ios 12.0 18.0 -replace -output "$binary.tmp" "$binary" && mv "$binary.tmp" "$binary"
done
chmod +x "$APP/$APP_NAME" "$APP/PlugIns/$HELPER/$HELPER_EXEC"

find "$APP" -type f \( -name '*.dylib' -o -name XUL \) -exec ldid -S {} \;
ldid -S "$APP/Frameworks/GeckoView.framework/GeckoView"
ldid -S"$ROOT_DIR/browser/Helper/Entitlements/Reynard-Helper.private.entitlements" "$APP/PlugIns/$HELPER/$HELPER_EXEC"
ldid -S"$ROOT_DIR/browser/Reynard/Entitlements/Reynard.private.entitlements" "$APP/$APP_NAME"

echo "== Symbols the test needs that iOS 12 may lack (for diagnosis)"
xcrun dyld_info -imports "$APP/Frameworks/libswift_Concurrency.dylib" 2>/dev/null | grep -i "swift_task\|swift_job\|swift_continuation" | head -n 20 || true

mkdir -p "$ROOT_DIR/dist"
(cd "$BUILD_DIR" && zip -qr "$ROOT_DIR/dist/FireGecko-iOS12-Test.ipa" Payload)
du -h "$ROOT_DIR/dist/FireGecko-iOS12-Test.ipa"
