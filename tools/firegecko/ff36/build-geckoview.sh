#!/bin/bash
# Builds Reynard's GeckoView.framework and helper extension for iOS 12, as
# tools/firegecko/ios12-app/build-ios12-app.sh does, into
# build/ff36-geckoview/xcode/Release-iphoneos (for Firefox 36 + Gecko).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
APP_SRC="$ROOT_DIR/tools/firegecko/ios12-app"
BUILD_DIR="$ROOT_DIR/build/ff36-geckoview"
SWIFT_TARGET="arm64-apple-ios12.0"
SWIFT_IOS12_FLAGS="-Xfrontend -disable-availability-checking -Xllvm -sil-disable-pass=object-outliner"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
CHKSTK="$BUILD_DIR/chkstk_darwin.o"
xcrun --sdk iphoneos clang -target "$SWIFT_TARGET" -c "$APP_SRC/chkstk_darwin.s" -o "$CHKSTK"
OBJC_OPT="$BUILD_DIR/objc_opt_compat.o"
xcrun --sdk iphoneos clang -target "$SWIFT_TARGET" -O2 -c "$APP_SRC/objc_opt_compat.c" -o "$OBJC_OPT"

echo "== GeckoView.framework + helper (iOS 12)"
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
[ -d "$BUILD_DIR/xcode/Release-iphoneos/GeckoView.framework" ] || { echo "GeckoView.framework did not build"; exit 1; }
