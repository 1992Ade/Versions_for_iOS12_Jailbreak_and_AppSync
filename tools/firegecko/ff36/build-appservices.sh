#!/bin/bash
# Builds Mozilla application-services v80.0.1 (the version Firefox for iOS
# 36.0 uses) from source with Xcode 16, for iOS 12 on arm64 devices:
# MozillaAppServices.framework (Rust megazord with NSS and SQLCipher, its
# Swift wrappers, Glean), SwiftProtobuf.framework and SwiftKeychainWrapper.framework,
# in build/ff36-deps.
#
# Mozilla only published it prebuilt (2021), with binary Swift modules that
# the Swift compiler of Xcode 16 refuses to import, so Firefox 36.0 can't be
# built against it.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
WORK="$ROOT_DIR/build/ff36-appservices"
OUT="$ROOT_DIR/build/ff36-deps"
AS_TAG="v80.0.1"
RUST_VERSION="1.52.1"
IOS_MIN="12.2"

rm -rf "$WORK" "$OUT"
mkdir -p "$WORK" "$OUT"
SRC="$WORK/src"

echo "== application-services $AS_TAG"
git clone -q --depth 1 --branch "$AS_TAG" --recurse-submodules --shallow-submodules \
	https://github.com/mozilla/application-services "$SRC"
cd "$SRC"

# Rust as in 2021, with only the iOS device target.
cat > rust-toolchain <<TOOLCHAIN
[toolchain]
channel = "$RUST_VERSION"
targets = ["aarch64-apple-ios"]
profile = "minimal"
TOOLCHAIN
rustup toolchain install "$RUST_VERSION" --profile minimal --target aarch64-apple-ios
rustc --version
# On the macos-15 runners rustup comes from Homebrew (/opt/homebrew/opt/rustup/bin),
# not ~/.cargo/bin, where Mozilla's Xcode scripts call cargo.
CARGO_BIN="$(command -v cargo)"
RUSTUP_HOME_DIR="${RUSTUP_HOME:-$HOME/.rustup}"
CARGO_HOME_DIR="${CARGO_HOME:-$HOME/.cargo}"
export CARGO_BIN RUSTUP_HOME_DIR CARGO_HOME_DIR
echo "cargo: $CARGO_BIN"
# Xcode 15+'s linkers (ld_classic included) reject the rlibs of Rust 1.52 when
# cargo links the host build scripts and proc macros: the rlib's metadata
# member ("lib.rmeta") isn't an object file. The host linker (aarch64-apple-
# darwin only; the iOS staticlib isn't linked by cargo) is a wrapper that links
# copies of the rlibs without that member. rustc still reads the originals.
HOST_CC="$WORK/host-cc-strip-rmeta.sh"
cat > "$HOST_CC" <<'WRAPPER'
#!/bin/bash
cache="${TMPDIR:-/tmp}/rlib-without-rmeta"
mkdir -p "$cache"
args=()
for arg in "$@"; do
	if [[ "$arg" == *.rlib && -f "$arg" ]]; then
		copy="$cache/$(printf '%s' "$arg" | shasum | cut -c1-16)-$(basename "$arg")"
		if [[ ! -f "$copy" || "$arg" -nt "$copy" ]]; then
			tmp="$copy.$$"
			cp "$arg" "$tmp"
			/usr/bin/ar d "$tmp" lib.rmeta 2>/dev/null
			/usr/bin/ranlib "$tmp" 2>/dev/null
			mv -f "$tmp" "$copy"
		fi
		args+=("$copy")
	else
		args+=("$arg")
	fi
done
exec /usr/bin/cc "${args[@]}"
WRAPPER
chmod +x "$HOST_CC"
echo 'int main(void){return 0;}' > "$WORK/t.c"
"$HOST_CC" "$WORK/t.c" -o "$WORK/t"
test -x "$WORK/t"
export HOST_CC

# arm64 devices only (no simulator slice), iOS 12 minimum.
python3 - <<'PY'
import re
p = "libs/build-all-ios.sh"
s = open(p).read()
s = s.replace('IOS_MIN_SDK_VERSION="11.0"', 'IOS_MIN_SDK_VERSION="12.2"')
s = s.replace('TARGET_ARCHS=("x86_64" "arm64")', 'TARGET_ARCHS=("arm64")')
# The x86_64-only NSS libraries (simulator) aren't built.
s = "\n".join(l for l in s.split("\n") if not l.rstrip().endswith('"x86_64"'))
open(p, "w").write(s)

p = "build-scripts/xc-universal-binary.sh"
s = open(p).read()
s = s.replace('LIBS_ARCHS=("x86_64" "arm64")', 'LIBS_ARCHS=("arm64")')
s = s.replace('IOS_TRIPLES=("x86_64-apple-ios" "aarch64-apple-ios")', 'IOS_TRIPLES=("aarch64-apple-ios")')
# One architecture: the "universal" library is the arm64 one.
start = s.index("UNIVERSAL_BINARY=")
s = s[:start] + '''UNIVERSAL_BINARY=${TARGETDIR}/universal/${RELDIR}/${STATIC_LIB_NAME}
mkdir -p "${TARGETDIR}/universal/${RELDIR}"
cp -f "${TARGETDIR}/aarch64-apple-ios/${RELDIR}/${STATIC_LIB_NAME}" "${UNIVERSAL_BINARY}"
'''
open(p, "w").write(s)

# The cargo of this machine (rustup proxy, which reads rust-toolchain), with
# the rustup and cargo homes kept through env -i.
import os
cargo = os.environ["CARGO_BIN"]
homes = ('RUSTUP_HOME="%s" CARGO_HOME="%s" CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER="%s"'
         % (os.environ["RUSTUP_HOME_DIR"], os.environ["CARGO_HOME_DIR"],
            os.environ["HOST_CC"]))
for p in ("build-scripts/xc-universal-binary.sh", "build-scripts/xc-cargo.sh"):
    s = open(p).read()
    assert '"${HOME}"/.cargo/bin/cargo' in s, p
    s = s.replace('"${HOME}"/.cargo/bin/cargo', homes + ' "%s"' % cargo)
    open(p, "w").write(s)
s = open("build-scripts/xc-universal-binary.sh").read()
s = s.replace('    env -i \\\n        PATH="${PATH}" \\\n',
              '    env -i \\\n        PATH="${PATH}" \\\n        HOME="${HOME}" \\\n', 1)
open("build-scripts/xc-universal-binary.sh", "w").write(s)

# NSS 3.65 builds with -Werror; Xcode 16's clang has new warnings
# (-Wunused-but-set-variable in lib/pkcs12/p12d.c).
p = "libs/build-nss-ios.sh"
s = open(p).read()
flag = "  -Dstatic_libs=1 \\\n"
assert flag in s
s = s.replace(flag, flag + "  -Ddisable_werror=1 \\\n", 1)
open(p, "w").write(s)

# No bitcode with Xcode 16.
p = "libs/build-sqlcipher-ios.sh"
s = open(p).read()
assert "  -fembed-bitcode \\\n" in s
s = s.replace("  -fembed-bitcode \\\n", "", 1)
# strchrnul exists only from iOS 16 in libSystem, but the new SDK declares it:
# SQLCipher's configure finds it and the app fails to launch on iOS 12
# ("Symbol not found: _strchrnul"). Tell configure it is missing.
lines = s.split("\n")
assert lines[0].startswith("#!")
lines.insert(1, "export ac_cv_func_strchrnul=no")
s = "\n".join(lines)
open(p, "w").write(s)
PY
grep -n 'ac_cv_func_strchrnul' libs/build-sqlcipher-ios.sh
grep -n 'disable_werror' libs/build-nss-ios.sh
grep -n 'TARGET_ARCHS=\|IOS_MIN_SDK_VERSION=' libs/build-all-ios.sh
grep -n 'LIBS_ARCHS=\|IOS_TRIPLES=\|UNIVERSAL_BINARY\|cargo"\? build\|HOME=' build-scripts/xc-universal-binary.sh

echo "== NSS and SQLCipher (arm64, iOS $IOS_MIN)"
(cd libs && ./build-all.sh ios)

echo "== SwiftProtobuf"
# Firefox 36.0 resolves 1.9.0, application-services v80 1.14.0: build the
# newer one, which both accept (1.x).
PROTOBUF_TAG="$(awk '/apple\/swift-protobuf/ {gsub(/"/, "", $3); print $3}' Cartfile.resolved)"
git clone -q --depth 1 --branch "$PROTOBUF_TAG" https://github.com/apple/swift-protobuf "$WORK/swift-protobuf"
CARTHAGE_BUILD="$SRC/Carthage/Build/iOS"
mkdir -p "$CARTHAGE_BUILD"
xcodebuild -project "$WORK/swift-protobuf/SwiftProtobuf.xcodeproj" -scheme SwiftProtobuf_iOS \
	-configuration Release -sdk iphoneos ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
	IPHONEOS_DEPLOYMENT_TARGET="$IOS_MIN" SWIFT_VERSION=5 \
	CONFIGURATION_BUILD_DIR="$CARTHAGE_BUILD" CODE_SIGNING_ALLOWED=NO \
	-derivedDataPath "$WORK/dd-protobuf" build | tail -n 20

echo "== SwiftKeychainWrapper"
# FxAClient imports it. Firefox 36.0 resolves 3.4.0, application-services v80
# 4.0.1: build the one MozillaAppServices is compiled against; build-ff36.sh
# puts it in place of Carthage's, as for SwiftProtobuf.
KEYCHAIN_TAG="$(awk '/jrendel\/SwiftKeychainWrapper/ {gsub(/"/, "", $3); print $3}' Cartfile.resolved)"
git clone -q --depth 1 --branch "$KEYCHAIN_TAG" https://github.com/jrendel/SwiftKeychainWrapper "$WORK/swift-keychain-wrapper"
xcodebuild -project "$WORK/swift-keychain-wrapper/SwiftKeychainWrapper.xcodeproj" -scheme SwiftKeychainWrapper \
	-configuration Release -sdk iphoneos ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
	IPHONEOS_DEPLOYMENT_TARGET="$IOS_MIN" SWIFT_VERSION=5 \
	CONFIGURATION_BUILD_DIR="$CARTHAGE_BUILD" CODE_SIGNING_ALLOWED=NO \
	-derivedDataPath "$WORK/dd-keychain" build | tail -n 20
test -d "$CARTHAGE_BUILD/SwiftKeychainWrapper.framework"

# MozillaAppServices' Xcode build rule runs "protoc --swift_out" on its .proto
# files: protoc (Homebrew) and the protoc-gen-swift plugin of the same
# SwiftProtobuf version as the framework, so the generated code matches it.
echo "== protoc-gen-swift $PROTOBUF_TAG"
PGS_DIR=""
if (cd "$WORK/swift-protobuf" && swift build -c release --product protoc-gen-swift 2>&1 | tail -n 5); then
	PGS_DIR="$(cd "$WORK/swift-protobuf" && swift build -c release --show-bin-path)"
fi
if [ ! -x "$PGS_DIR/protoc-gen-swift" ]; then
	echo "swift build failed: xcodebuild"
	xcodebuild -project "$WORK/swift-protobuf/SwiftProtobuf.xcodeproj" -target protoc-gen-swift \
		-configuration Release -sdk macosx SYMROOT="$WORK/pgs" CODE_SIGNING_ALLOWED=NO build | tail -n 5
	PGS_DIR="$WORK/pgs/Release"
fi
test -x "$PGS_DIR/protoc-gen-swift"
export PATH="$PGS_DIR:$PATH"
command -v protoc
protoc --version
protoc-gen-swift --version || true

# Glean metrics: Xcode 16 checks that every source exists before running any
# script phase, and the "Generate Glean metrics" phase declares its output
# elsewhere ($DERIVED_FILE_DIR) than the source the target compiles
# (MozillaAppServices/Generated/Metrics.swift): generate it here, as the phase
# does. glean_parser 3.2.0 imports pkg_resources: setuptools < 81 in its venv.
echo "== Glean metrics"
(
	cd megazords/ios
	python3 -m venv .venv
	.venv/bin/pip install -q "pip>=20.3" "setuptools<81"
	SOURCE_ROOT="$PWD" PROJECT=MozillaAppServices \
		bash ../../components/external/glean/glean-core/ios/sdk_generator.sh --allow-reserved \
		../../components/external/glean/glean-core/metrics.yaml \
		../../components/external/glean/glean-core/pings.yaml \
		../../components/nimbus/metrics.yaml | grep -v "^warning:" | tail -n 5
)
test -s megazords/ios/MozillaAppServices/Generated/Metrics.swift
ls -la megazords/ios/MozillaAppServices/Generated/

echo "== MozillaAppServices.framework"
xcodebuild -project megazords/ios/MozillaAppServices.xcodeproj -scheme MozillaAppServices \
	-configuration Release -sdk iphoneos ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
	IPHONEOS_DEPLOYMENT_TARGET="$IOS_MIN" SWIFT_VERSION=5 \
	FRAMEWORK_SEARCH_PATHS="$CARTHAGE_BUILD \$(inherited)" \
	CONFIGURATION_BUILD_DIR="$CARTHAGE_BUILD" CODE_SIGNING_ALLOWED=NO \
	-derivedDataPath "$WORK/dd-appservices" build 2>&1 | tee "$WORK/appservices-build.log" | grep -E "error:|warning: .*deprecated|\*\* BUILD" | head -n 200 || true
if ! grep -q "BUILD SUCCEEDED" "$WORK/appservices-build.log"; then
	echo "== appservices-build.log: failures"
	grep -nE "error|fatal|No such file|not found|cannot|failed" "$WORK/appservices-build.log" | grep -v "error_help\|ERROR_MSG" | head -n 80 || true
	echo "== appservices-build.log: last 120 lines"
	tail -n 120 "$WORK/appservices-build.log"
	exit 1
fi

cp -R "$CARTHAGE_BUILD/MozillaAppServices.framework" "$CARTHAGE_BUILD/SwiftProtobuf.framework" \
	"$CARTHAGE_BUILD/SwiftKeychainWrapper.framework" "$OUT/"
# Glean's generator script, which Firefox 36.0's bootstrap takes from the framework.
find "$SRC/components/external/glean" -name sdk_generator.sh -path "*ios*" -exec cp {} "$OUT/" \; -quit
echo "== Done"
ls -la "$OUT"
xcrun vtool -show-build "$OUT/MozillaAppServices.framework/MozillaAppServices" | head -n 12
