#!/bin/bash
# Selector audit of an IPA (see ios12_selectors.py). Usage: run-audit.sh <ipa>
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IPA="$1"
WORK="$(mktemp -d)"
unzip -q "$IPA" -d "$WORK/ipa"
APP="$(find "$WORK/ipa/Payload" -maxdepth 1 -name '*.app' | head -1)"
SDKS="$WORK/theos-sdks"
git clone -q --depth 1 --filter=blob:none --no-checkout https://github.com/theos/sdks "$SDKS"
NEWER="$(git -C "$SDKS" ls-tree --name-only HEAD | grep -E '^iPhoneOS[0-9.]+\.sdk$' | sort -V | tail -1)"
echo "SDKs: iPhoneOS12.4.sdk and $NEWER"
git -C "$SDKS" sparse-checkout set --no-cone "/iPhoneOS12.4.sdk/**/*.h" "/$NEWER/**/*.h"
git -C "$SDKS" checkout -q
pip install -q "lief>=0.15,<0.17"
python3 "$ROOT/tools/audit/ios12_selectors.py" "$APP" "$SDKS/iPhoneOS12.4.sdk" "$SDKS/$NEWER" \
	--sources "$ROOT/patches" "$ROOT/tools/firegecko" "$ROOT/browser" | tee "${AUDIT_OUT:-/dev/null}"
