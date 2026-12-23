#!/bin/bash
# Type-checks (and runs the SIL checks: definite initialization, captures) the iOS 12 Swift sources (after prepare.sh) against the iOS SDK
# with an iOS 12.2 deployment target. Usage: typecheck.sh ViPER/upstream
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
UP="$(cd "$1" && pwd)"
HDR="$(mktemp -d)/Bridge.h"
printf '#import "ViperBridge.h"\n#import "ViperAudioTap.h"\n#import "ViperSystemLink.h"\n' > "$HDR"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
find "$UP/App" -name '*.swift' | sort > /tmp/swift-files.txt
set +e
xcrun -sdk iphoneos swiftc -wmo -emit-sil -Onone -o /dev/null -target arm64-apple-ios12.2 -sdk "$SDK" -swift-version 5 \
  -import-objc-header "$HDR" -Xcc -I"$UP/Engine" -Xcc -I"$UP/ViPERDSP" -Xcc -I"$UP/ViPERDSP/include" \
  $(cat /tmp/swift-files.txt | tr '\n' ' ') "$HERE/TypecheckStubs.swift" > /tmp/typecheck.log 2>&1
RC=$?
set -e
grep -E "error:" /tmp/typecheck.log | grep -v "^ *|" | sed "s|$UP/||" | sort -u | head -200 || true
if [ $RC -ne 0 ]; then
  echo "swiftc exit $RC, $(grep -c 'error:' /tmp/typecheck.log || true) error lines"; tail -30 /tmp/typecheck.log; exit 1
fi
echo "typecheck OK (iOS 12.2)"
