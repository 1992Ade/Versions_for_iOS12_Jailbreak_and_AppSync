#!/bin/bash
# Swift syntax check of FireGecko for iOS 12 without a Mac: prepares Firefox
# 36's patched source as build-ff36.sh does (PREPARE_ONLY=1), then parses
# every Swift file of the app, its extensions and the light iOS 12 app with
# `swiftc -parse`. It catches syntax errors (a brace, a typo, a broken patch
# or sed) in a few minutes on Linux; types and UIKit are checked only by the
# real build on macOS.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
SRC="$ROOT_DIR/build/ff36/src"

PREPARE_ONLY=1 bash "$ROOT_DIR/tools/firegecko/ff36/build-ff36.sh"

swiftc --version
files=()
while IFS= read -r file; do files+=("$file"); done < <(
	find "$SRC/Client" "$SRC/Extensions" "$SRC/Shared" "$SRC/Storage" "$SRC/Providers" \
		"$ROOT_DIR/tools/firegecko/ios12-app" -name '*.swift' -type f | sort
)
echo "== parsing ${#files[@]} Swift files"
failed=0
for file in "${files[@]}"; do
	if ! out="$(swiftc -parse "$file" 2>&1)"; then
		echo "$out" | grep -E "error:" | sed "s#$ROOT_DIR/##"
		failed=$((failed + 1))
	fi
done
if [ "$failed" -ne 0 ]; then
	echo "== $failed file(s) with Swift syntax errors"
	exit 1
fi
echo "== no Swift syntax error"
