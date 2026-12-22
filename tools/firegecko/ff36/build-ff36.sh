#!/bin/bash
# Builds Firefox for iOS 36.0 (the last version for iOS 12, August 2021)
# with Xcode 16 for iOS 12 on arm64 devices, signed with ldid for jailbreak
# + AppSync: dist/Firefox36-iOS12-Jailbreak-AppSync.ipa.
#
# Stage 1 of the "Firefox 36 + Gecko" port: Mozilla's source at tag v36.0,
# unchanged apart from tools/firegecko/ff36/patches/*.patch (what Xcode 16
# needs), still on WebKit. Needs build/ff36-deps from build-appservices.sh.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
HERE="$ROOT_DIR/tools/firegecko/ff36"
WORK="$ROOT_DIR/build/ff36"
DEPS="$ROOT_DIR/build/ff36-deps"
SRC="$WORK/src"
DIST="$ROOT_DIR/dist"
FF_TAG="v36.0"
IOS_MIN="12.0"
SCHEME="Fennec"
CONFIGURATION="Fennec"

test -d "$DEPS/MozillaAppServices.framework" || {
	echo "build/ff36-deps is missing: run build-appservices.sh first" >&2
	exit 1
}

rm -rf "$WORK"
mkdir -p "$WORK" "$DIST"

echo "== firefox-ios $FF_TAG"
git clone -q --depth 1 --branch "$FF_TAG" https://github.com/mozilla-mobile/firefox-ios "$SRC"
cd "$SRC"
git log -1 --format='%H %cd'

shopt -s nullglob
for patch in "$HERE"/patches/*.patch; do
	echo "== patch $(basename "$patch")"
	git apply --whitespace=nowarn "$patch"
done
shopt -u nullglob

# Carthage dependencies the app and its extensions link, at Mozilla's
# resolved versions, without the test-only ones (KIF, MappaMundi, A-Star).
# application-services and SwiftProtobuf come from build-appservices.sh,
# built from source for iOS 12.
grep -v -E '"(mozilla/application-services|apple/swift-protobuf|kif-framework/KIF|mozilla-mobile/MappaMundi|Dev1an/A-Star)"' \
	Cartfile.resolved > "$WORK/Cartfile.resolved"
cp "$WORK/Cartfile.resolved" Cartfile.resolved
cp "$WORK/Cartfile.resolved" Cartfile
cat Cartfile.resolved

# Settings for every dependency: iOS 12 minimum (Xcode 16 has no libarclite
# for older targets), no warnings as errors.
CARTHAGE_XCCONFIG="$WORK/carthage.xcconfig"
cat > "$CARTHAGE_XCCONFIG" <<XCCONFIG
IPHONEOS_DEPLOYMENT_TARGET = $IOS_MIN
SWIFT_TREAT_WARNINGS_AS_ERRORS = NO
GCC_TREAT_WARNINGS_AS_ERRORS = NO
ENABLE_BITCODE = NO
ENABLE_USER_SCRIPT_SANDBOXING = NO
CODE_SIGNING_ALLOWED = NO
XCCONFIG

echo "== Carthage"
CARTHAGE="$(command -v carthage)"
carthage version
# Built dependencies are kept between runs (build/ff36-carthage, cached by
# the workflow) as long as Cartfile.resolved and the settings don't change.
CARTHAGE_CACHE="$ROOT_DIR/build/ff36-carthage"
CARTHAGE_KEY="$(cat Cartfile.resolved "$CARTHAGE_XCCONFIG" | shasum | cut -c1-16)"
if [ -f "$CARTHAGE_CACHE/key" ] && [ "$(cat "$CARTHAGE_CACHE/key")" = "$CARTHAGE_KEY" ]; then
	echo "Carthage dependencies from cache ($CARTHAGE_KEY)"
	mkdir -p Carthage
	cp -R "$CARTHAGE_CACHE/Build" Carthage/
	# Checkouts are still needed (shavar-prod-lists for the content blocker).
	carthage checkout
else
	XCODE_XCCONFIG_FILE="$CARTHAGE_XCCONFIG" carthage bootstrap --platform iOS --use-xcframeworks \
		--no-use-binaries --log-path "$WORK/carthage.log" || {
		echo "== Carthage failed, end of its log:"
		grep -E "error:|\*\* BUILD FAILED" "$WORK/carthage.log" | head -n 80 || true
		tail -n 60 "$WORK/carthage.log"
		exit 1
	}
	rm -rf "$CARTHAGE_CACHE"
	mkdir -p "$CARTHAGE_CACHE"
	cp -R Carthage/Build "$CARTHAGE_CACHE/"
	echo "$CARTHAGE_KEY" > "$CARTHAGE_CACHE/key"
fi

# The project expects device frameworks in Carthage/Build/iOS.
mkdir -p Carthage/Build/iOS
for xcf in Carthage/Build/*.xcframework; do
	slice="$(find "$xcf" -maxdepth 1 -type d -name 'ios-arm64*' ! -name '*simulator*' | head -n 1)"
	test -n "$slice" || { echo "No device slice in $xcf" >&2; exit 1; }
	cp -R "$slice"/*.framework Carthage/Build/iOS/
done
cp -R "$DEPS/MozillaAppServices.framework" "$DEPS/SwiftProtobuf.framework" Carthage/Build/iOS/
cp "$DEPS/sdk_generator.sh" ./sdk_generator.sh
ls Carthage/Build/iOS

# carthage copy-frameworks is called by an absolute Intel Homebrew path.
sed -i '' "s#/usr/local/bin/carthage#$CARTHAGE#g" Client.xcodeproj/project.pbxproj

echo "== User scripts (webpack)"
npm install --no-audit --no-fund
npm run build

echo "== Content blocker lists"
(cd content-blocker-lib-ios/ContentBlockerGen && swift run)

echo "== $SCHEME"
APP_XCCONFIG="$WORK/app.xcconfig"
cat > "$APP_XCCONFIG" <<XCCONFIG
IPHONEOS_DEPLOYMENT_TARGET = $IOS_MIN
SWIFT_TREAT_WARNINGS_AS_ERRORS = NO
GCC_TREAT_WARNINGS_AS_ERRORS = NO
ENABLE_USER_SCRIPT_SANDBOXING = NO
CODE_SIGNING_ALLOWED = NO
CODE_SIGNING_REQUIRED = NO
CODE_SIGN_IDENTITY =
DEVELOPMENT_TEAM =
XCCONFIG
set +e
XCODE_XCCONFIG_FILE="$APP_XCCONFIG" xcodebuild -project Client.xcodeproj -scheme "$SCHEME" \
	-configuration "$CONFIGURATION" -sdk iphoneos -arch arm64 ONLY_ACTIVE_ARCH=NO \
	-derivedDataPath "$WORK/dd" build > "$WORK/xcodebuild.log" 2>&1
status=$?
set -e
grep -E "error:|\*\* BUILD" "$WORK/xcodebuild.log" | sort -u | head -n 300
if [ "$status" -ne 0 ]; then
	echo "== xcodebuild failed ($status), end of log:"
	tail -n 80 "$WORK/xcodebuild.log"
	exit 1
fi

APP_BUILT="$(find "$WORK/dd/Build/Products" -maxdepth 2 -name "$SCHEME.app" -type d | head -n 1)"
test -n "$APP_BUILT"
PAYLOAD="$WORK/Payload"
mkdir -p "$PAYLOAD"
cp -R "$APP_BUILT" "$PAYLOAD/"
APP="$PAYLOAD/$SCHEME.app"

echo "== Mach-O minimum versions"
find "$APP" -type f -perm -u+x | while read -r bin; do
	if file "$bin" | grep -q "Mach-O"; then
		printf '%s ' "${bin#$PAYLOAD/}"
		xcrun vtool -show-build "$bin" 2>/dev/null | awk '/minos/ {print $2}' | head -n 1
	fi
done

echo "== Imports missing on iOS 12"
IOS12_SDK_REPO="$WORK/theos-sdks"
if git clone -q --depth 1 --filter=blob:none --no-checkout https://github.com/theos/sdks "$IOS12_SDK_REPO" \
	&& git -C "$IOS12_SDK_REPO" sparse-checkout set --no-cone '/iPhoneOS12.4.sdk/**/*.tbd' \
	&& git -C "$IOS12_SDK_REPO" checkout -q; then
	python3 "$ROOT_DIR/tools/firegecko/ios12-app/check-ios12-symbols.py" "$APP" "$IOS12_SDK_REPO/iPhoneOS12.4.sdk" || true
else
	echo "iOS 12 symbol check skipped: could not fetch theos/sdks."
fi

echo "== Signing"
ENTITLEMENTS="$SRC/Extensions/Entitlements/Fennec.entitlements"
find "$APP" -name '*.dylib' -exec ldid -S {} \;
find "$APP/Frameworks" -maxdepth 1 -name '*.framework' | while read -r fw; do
	ldid -S "$fw/$(basename "$fw" .framework)"
done
find "$APP/PlugIns" -maxdepth 1 -name '*.appex' 2>/dev/null | while read -r ext; do
	exec_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$ext/Info.plist")"
	ldid -S"$ENTITLEMENTS" "$ext/$exec_name"
done
ldid -S"$ENTITLEMENTS" "$APP/$SCHEME"

OUTPUT="$DIST/Firefox36-iOS12-Jailbreak-AppSync.ipa"
rm -f "$OUTPUT"
(cd "$WORK" && zip -qry "$OUTPUT" Payload)
ls -la "$OUTPUT"
