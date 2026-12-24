#!/bin/bash
# Builds FireGecko-<version>-Jailbreak-AppSync.ipa: FireGecko for iOS 12 to 14 on a
# jailbroken device with AppSync Unified (iOS 14: TrollStore works too).
# Gecko built for iOS 12, Reynard's GeckoView and helper extension, and
# FireGecko's light UIKit interface (tools/firegecko/ios12-app).
# Needs Xcode 16 and the iOS 12 Gecko dist in engine/.
#
# GeckoView's Swift layer uses Swift concurrency, which Swift only allows from
# iOS 13: the Swift code is compiled for iOS 12 with that check lifted (see
# SWIFT_TARGET), the back-deployed concurrency runtime is embedded, and the
# declared minimum of what is still built for 13 is lowered to 12.0. The
# app's own code uses no API newer than iOS 12.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
APP_SRC="$ROOT_DIR/tools/firegecko/ios12-app"
BUILD_DIR="$ROOT_DIR/build/ios12-app"
GECKO_SRC="$ROOT_DIR/engine/firefox"
GECKO_DIST="$GECKO_SRC/obj-aarch64-apple-ios/dist"
APP_NAME="FireGecko"
BUNDLE_ID="com.1992ade.firegecko.legacy"
HELPER="Reynard Helper.appex"
# Swift is compiled for iOS 12, so that the compiler generates code for iOS
# 12's Swift 5.0 runtime. Built for iOS 13 (until 1.7.3), it assumed the 5.1
# runtime, and iOS 12 freed objects it shouldn't have
# (GeckoEventDispatcherWrapper.activate(), DispatchQueue(label:) on 12.5.8,
# even without the ObjectOutliner pass). Swift only allows concurrency from
# iOS 13: -disable-availability-checking lifts that check, and the
# back-deployed concurrency runtime is embedded below.
SWIFT_TARGET="arm64-apple-ios12.0"
SWIFT_IOS12_FLAGS="-Xfrontend -disable-availability-checking -Xllvm -sil-disable-pass=object-outliner"
PB=/usr/libexec/PlistBuddy

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

# iOS 13 code calls ___chkstk_darwin, which iOS 12's libSystem lacks: each
# binary built for iOS 13 links its own copy (chkstk_darwin.s).
CHKSTK="$BUILD_DIR/chkstk_darwin.o"
xcrun --sdk iphoneos clang -target "$SWIFT_TARGET" -c "$APP_SRC/chkstk_darwin.s" -o "$CHKSTK"
# Same for the objc_opt_* shortcuts of libobjc (iOS 13 and later).
OBJC_OPT="$BUILD_DIR/objc_opt_compat.o"
xcrun --sdk iphoneos clang -target "$SWIFT_TARGET" -O2 -c "$APP_SRC/objc_opt_compat.c" -o "$OBJC_OPT"
# Built for iOS 12, swiftc links the Swift 5.0 compatibility libraries
# (libswiftCompatibility50...) itself.

echo "== GeckoView.framework + helper (iOS 13 Swift)"
cat > "$BUILD_DIR/ios12.xcconfig" <<XCCONFIG
#include "$ROOT_DIR/browser/Configuration/Reynard.xcconfig"
IPHONEOS_DEPLOYMENT_TARGET = 12.0
OTHER_LDFLAGS = \$(inherited) $CHKSTK $OBJC_OPT
OTHER_SWIFT_FLAGS = \$(inherited) $SWIFT_IOS12_FLAGS
XCCONFIG
xcodebuild build \
	-project "$ROOT_DIR/browser/Reynard.xcodeproj" \
	-target GeckoView \
	-target "Reynard Helper" \
	-sdk iphoneos \
	-arch arm64 \
	-configuration Release \
	-xcconfig "$BUILD_DIR/ios12.xcconfig" \
	SYMROOT="$BUILD_DIR/xcode" \
	IPHONEOS_DEPLOYMENT_TARGET=12.0 \
	CODE_SIGNING_ALLOWED=NO \
	CODE_SIGNING_REQUIRED=NO \
	CODE_SIGN_IDENTITY="" \
	| grep -E "error:|\*\* BUILD" || true
PRODUCTS="$BUILD_DIR/xcode/Release-iphoneos"
[ -d "$PRODUCTS/GeckoView.framework" ] || { echo "GeckoView.framework did not build"; exit 1; }

APP="$BUILD_DIR/Payload/$APP_NAME.app"
mkdir -p "$APP/Frameworks" "$APP/PlugIns"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
INCLUDES=(
	-I "$GECKO_DIST/include" -I "$GECKO_DIST/include/GeckoView"
	-I "$ROOT_DIR/browser/GeckoView" -I "$ROOT_DIR/browser/GeckoView/Runtime"
	-I "$ROOT_DIR/browser/GeckoView/Support" -I "$ROOT_DIR/browser/Helper"
	-I "$ROOT_DIR/browser/Reynard/Bridging" -I "$ROOT_DIR/browser/Reynard/JIT"
	-I "$ROOT_DIR/browser/Reynard/JIT/RPPairing" -I "$ROOT_DIR/browser/Reynard/Shared"
	-I "$APP_SRC"
)

echo "== Entitlement and root spawn helpers (Objective-C)"
xcrun --sdk iphoneos clang -target "$SWIFT_TARGET" -isysroot "$SDK" -fobjc-arc -fmodules -O2 \
	-c "$APP_SRC/GeckoUtils.m" -o "$BUILD_DIR/GeckoUtils.o"
xcrun --sdk iphoneos clang -target "$SWIFT_TARGET" -isysroot "$SDK" -fobjc-arc -fmodules -O2 \
	-c "$APP_SRC/CrashCatcher.m" -o "$BUILD_DIR/CrashCatcher.o"

echo "== FireGecko app"
# -disable-availability-checking makes every Swift `#available` true: code for
# a newer iOS would run on iOS 12. Use GeckoOS.isAtLeast() instead.
if grep -rnE '#(un)?available[[:space:]]*\(' "$APP_SRC" "$ROOT_DIR/browser/GeckoView" "$ROOT_DIR/browser/Helper" --include='*.swift'; then
	echo "error: #available in Swift built with -disable-availability-checking (always true): use GeckoOS.isAtLeast()" >&2
	exit 1
fi
xcrun --sdk iphoneos swiftc \
	-target "$SWIFT_TARGET" -sdk "$SDK" -O -swift-version 5 -module-name "$APP_NAME" \
	$SWIFT_IOS12_FLAGS \
	-F "$PRODUCTS" -framework GeckoView \
	-import-objc-header "$APP_SRC/Bridging.h" \
	"${INCLUDES[@]}" \
	-L "$GECKO_DIST/bin" "$GECKO_DIST/bin/XUL" \
	-lmozglue -lnss3 -lfreebl3 -lsoftokn3 -llgpllibs -lmozavcodec -lmozavutil -lgkcodecs \
	-Xlinker -rpath -Xlinker @executable_path/Frameworks \
	-Xlinker -rpath -Xlinker @executable_path/Frameworks/GeckoView.framework \
	"$APP_SRC"/*.swift "$BUILD_DIR/GeckoUtils.o" "$BUILD_DIR/CrashCatcher.o" "$CHKSTK" "$OBJC_OPT" -o "$APP/$APP_NAME"

cp "$APP_SRC/Info.plist" "$APP/Info.plist"
$PB -c "Set :CFBundleVersion ${GITHUB_RUN_NUMBER:-1}" "$APP/Info.plist"
xcrun ibtool --compile "$APP/LaunchScreen.storyboardc" "$APP_SRC/LaunchScreen.storyboard" \
	--minimum-deployment-target 12.0

echo "== App icon"
ICON="$APP_SRC/Resources/AppIcon.png"
for spec in "AppIcon60x60@2x:120" "AppIcon60x60@3x:180" "AppIcon76x76@2x~ipad:152" "AppIcon83.5x83.5@2x~ipad:167"; do
	name="${spec%%:*}"
	size="${spec##*:}"
	sips -z "$size" "$size" "$ICON" --out "$APP/$name.png" > /dev/null
done

cp -R "$PRODUCTS/GeckoView.framework" "$APP/Frameworks/"
cp -R "$PRODUCTS/$HELPER" "$APP/PlugIns/"

# Gecko binaries and resources, as Reynard's Copy Gecko Stuff phase does.
GECKO_DIST="$GECKO_DIST" GECKO_SRC="$GECKO_SRC" TARGET_BUILD_DIR="$BUILD_DIR/Payload" \
	WRAPPER_NAME="$APP_NAME.app" CODE_SIGNING_ALLOWED=NO \
	sh "$ROOT_DIR/browser/Scripts/AddGecko.sh" > /dev/null

# Back-deployed Swift concurrency runtime (iOS < 15).
CONCURRENCY="$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift-5.5/iphoneos/libswift_Concurrency.dylib"
cp "$CONCURRENCY" "$APP/Frameworks/"

echo "== JIT helper for jailbroken devices"
xcrun --sdk iphoneos clang -arch arm64 -isysroot "$SDK" -miphoneos-version-min=12.0 -Os \
	"$ROOT_DIR/browser/Reynard/JIT/Unsandboxed/ptrace_jit.c" -o "$APP/jb_ptrace_jit"
chmod 0755 "$APP/jb_ptrace_jit"

$PB -c "Set :CFBundleIdentifier $BUNDLE_ID.Helper" "$APP/PlugIns/$HELPER/Info.plist"
# com.apple.ar.viewer only exists from iOS 13: installd refuses the helper on
# iOS 12. Share extensions exist on every version; Gecko launches the helper
# by identifier.
$PB -c "Set :NSExtension:NSExtensionPointIdentifier com.apple.share-services" "$APP/PlugIns/$HELPER/Info.plist"
for plist in "$APP/PlugIns/$HELPER/Info.plist" "$APP/Frameworks/GeckoView.framework/Info.plist"; do
	$PB -c "Set :MinimumOSVersion 12.0" "$plist" 2>/dev/null || $PB -c "Add :MinimumOSVersion string 12.0" "$plist"
done

# Symbol maps of our own code, for reading device crash reports (offsets in
# the report minus the image's load address): printed before stripping.
for file in "$APP/$APP_NAME" "$APP/Frameworks/GeckoView.framework/GeckoView" "$APP/PlugIns/$HELPER/${HELPER%.appex}"; do
	[ -f "$file" ] || continue
	echo "== symbol map ${file#"$APP"/} $(xcrun dwarfdump --uuid "$file" | awk '{print $2}' | head -1)"
	xcrun nm -n --defined-only "$file" | awk '$2 ~ /^[tT]$/ {print $1, $3}' | xcrun swift-demangle --simplified | sed 's/^/symbol /'
done

# Debug symbols are not needed on device.
find "$APP" -type f \( -name '*.dylib' -o -name 'XUL' -o -perm -u+x \) | while read -r file; do
	if file "$file" | grep -q 'Mach-O'; then
		xcrun strip -S -x "$file" 2>/dev/null || true
	fi
done

# Nothing may still ask iOS for the functions above (iOS 13 and later): the
# app crashes on iOS 12 otherwise.
IOS13_ONLY='^(___chkstk_darwin|_objc_opt_(self|class|new|isKindOfClass|respondsToSelector))$'
MISSING=""
while read -r file; do
	if file "$file" | grep -q 'Mach-O'; then
		for symbol in $(xcrun nm -u "$file" 2>/dev/null | grep -E "$IOS13_ONLY"); do
			MISSING="$MISSING ${file#"$APP"/}:$symbol"
		done
	fi
done < <(find "$APP" -type f)
if [ -n "$MISSING" ]; then
	echo "error: these binaries need functions that only exist from iOS 13:$MISSING"
	exit 1
fi
echo "No binary needs ___chkstk_darwin or objc_opt_* from iOS."
# Static objects need swift_initStaticObject: none should be left in our Swift
# code (see SWIFT_IOS12_FLAGS).
for file in "$APP/$APP_NAME" "$APP/Frameworks/GeckoView.framework/GeckoView" "$APP/PlugIns/$HELPER/${HELPER%.appex}"; do
	if xcrun nm -u "$file" 2>/dev/null | grep -q '_swift_initStaticObject'; then
		echo "warning: ${file#"$APP"/} still has static Swift objects (swift_initStaticObject)"
	else
		echo "No static Swift objects in ${file#"$APP"/}."
	fi
done

# Report (never fails the build): every symbol the app takes from iOS that
# iOS 12 lacks, from the iOS 12.4 SDK's .tbd files (theos/sdks).
IOS12_SDK_REPO="$BUILD_DIR/theos-sdks"
if git clone -q --depth 1 --filter=blob:none --no-checkout https://github.com/theos/sdks "$IOS12_SDK_REPO" \
	&& git -C "$IOS12_SDK_REPO" sparse-checkout set --no-cone '/iPhoneOS12.4.sdk/**/*.tbd' \
	&& git -C "$IOS12_SDK_REPO" checkout -q; then
	python3 "$APP_SRC/check-ios12-symbols.py" "$APP" "$IOS12_SDK_REPO/iPhoneOS12.4.sdk" || true
else
	echo "iOS 12 symbol check skipped: could not fetch theos/sdks."
fi

# Declare iOS 12 as minimum in every Mach-O built for 13 (vtool), then sign.
HELPER_EXEC="$($PB -c 'Print :CFBundleExecutable' "$APP/PlugIns/$HELPER/Info.plist")"
for binary in "$APP/$APP_NAME" "$APP/Frameworks/GeckoView.framework/GeckoView" \
	"$APP/PlugIns/$HELPER/$HELPER_EXEC" "$APP/Frameworks/libswift_Concurrency.dylib"; do
	xcrun vtool -set-build-version ios 12.0 18.0 -replace -output "$binary.tmp" "$binary" && mv "$binary.tmp" "$binary"
done
chmod +x "$APP/$APP_NAME" "$APP/PlugIns/$HELPER/$HELPER_EXEC"

find "$APP" -type f \( -name '*.dylib' -o -name XUL \) -exec ldid -S {} \;
ldid -S "$APP/Frameworks/GeckoView.framework/GeckoView"
ldid -S"$ROOT_DIR/browser/Reynard/JIT/Unsandboxed/ptrace_jit.entitlements" "$APP/jb_ptrace_jit"
ldid -S"$ROOT_DIR/browser/Helper/Entitlements/Reynard-Helper.private.entitlements" "$APP/PlugIns/$HELPER/$HELPER_EXEC"
ldid -S"$APP_SRC/FireGecko.entitlements" "$APP/$APP_NAME"

VERSION="$($PB -c 'Print :CFBundleShortVersionString' "$APP/Info.plist")"
OUTPUT="$ROOT_DIR/dist/FireGecko-$VERSION-Jailbreak-AppSync.ipa"
mkdir -p "$ROOT_DIR/dist"
rm -f "$ROOT_DIR"/dist/FireGecko-*Jailbreak-AppSync.ipa
(cd "$BUILD_DIR" && zip -qr "$OUTPUT" Payload)
du -h "$OUTPUT"
