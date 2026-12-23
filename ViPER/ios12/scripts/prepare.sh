#!/bin/bash
# ViPER Player for iOS 12 — turns an upstream checkout (1992Ade/viper-ios at
# ViPER/UPSTREAM) into the iOS 12 build tree. Run before integrate.rb:
#   ViPER/ios12/scripts/prepare.sh ViPER/upstream
#
# - The SwiftUI/Combine interface (iOS 13+) is replaced by the UIKit port in
#   ViPER/ios12/App (same files and names where possible).
# - No jailbreak tweak, no ViPER4iOS standalone app: TweakInstaller goes, no
#   .deb is bundled, system mode stays off.
# - integrate.rb targets iOS 12.2 (first iOS with the Swift runtime built in).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
UP="$(cd "$1" && pwd)"

rm -rf "$UP/App/UI" "$UP/App/Service/TweakInstaller.swift" "$UP/Resources/Tweak"
cp -R "$HERE/App/." "$UP/App/"

ruby -i -pe 'sub(/^DEPLOYMENT_TARGET = .14\.0.$/, "DEPLOYMENT_TARGET = \x2712.2\x27")' "$UP/scripts/integrate.rb"
grep -q "^DEPLOYMENT_TARGET = '12.2'" "$UP/scripts/integrate.rb" || { echo "deployment target not patched"; exit 1; }

# VLC's SiriKit coordinator (iOS 14+) makes the linker import
# INMediaItemResolutionResult (iOS 13) strongly: on iOS 12, dyld stops the
# app at launch ("Symbol not found"). Intents and its Swift overlay are linked
# weakly, so missing symbols are just nil there.
ruby -i -pe "sub(/'-Wl,-no_fixup_chains', /, %q('-Wl,-no_fixup_chains', '-Wl,-weak_framework,Intents', '-Wl,-weak-lswiftIntents', ))" "$UP/scripts/integrate.rb"
grep -q "weak_framework,Intents" "$UP/scripts/integrate.rb" || { echo "weak Intents not patched"; exit 1; }

# Material Design Icons in place of SF Symbols, copied with the other icons.
ruby -i -pe 'sub(/^# --- Branding:/, "Dir[File.join(ROOT, \x27Resources\x27, \x27ViperIcons\x27, \x27*.imageset\x27)].each { |d| FileUtils.rm_rf(File.join(assets, File.basename(d))); FileUtils.cp_r(d, assets) }\n\n# --- Branding:")' "$UP/scripts/integrate.rb"
grep -q "ViperIcons" "$UP/scripts/integrate.rb" || { echo "icon copy not patched"; exit 1; }
rm -rf "$UP/Resources/ViperIcons"
cp -R "$HERE/Resources/Icons" "$UP/Resources/ViperIcons"

# Nothing of the iOS 13+ interface may be left.
if grep -rlE "^import (SwiftUI|Combine)" "$UP/App"; then echo "SwiftUI/Combine still imported"; exit 1; fi
echo "iOS 12 tree ready: $(find "$UP/App" -name '*.swift' | wc -l | tr -d ' ') Swift files, $(ls -d "$UP"/Resources/ViperIcons/*.imageset | wc -l | tr -d ' ') icons"
