#!/bin/bash
# Builds Firefox for iOS 36.0 (the last version for iOS 12, August 2021)
# with Xcode 16 for iOS 12 on arm64 devices, signed with ldid for jailbreak
# + AppSync: dist/FireGecko-<version>-iOS12-Jailbreak-AppSync.ipa (FireGecko for iOS 12).
#
# Mozilla's source at tag v36.0 with tools/firegecko/ff36/patches/*.patch
# (what Xcode 16 needs). FF36_ENGINE=gecko (the default) also puts Gecko in
# place of WebKit for browsing (gecko-patches/, gecko/ and FireGecko's
# iOS 12 Gecko layer from tools/firegecko/ios12-app), and needs the iOS 12
# Gecko dist in engine/; FF36_ENGINE=webkit builds Firefox 36 as Mozilla did.
# Needs build/ff36-deps from build-appservices.sh.
set -euo pipefail
trap 'echo "== failed at line $LINENO: $BASH_COMMAND" >&2' ERR
# PREPARE_ONLY=1: only prepare Firefox 36's patched source in build/ff36/src
# (any OS), for the Swift syntax check on Linux (check-swift-syntax.sh).
PREPARE_ONLY="${PREPARE_ONLY:-}"
# In-place sed on macOS (BSD) and Linux (GNU).
sedi() { if command sed --version >/dev/null 2>&1; then command sed -i "$@"; else command sed -i '' "$@"; fi; }

ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
HERE="$ROOT_DIR/tools/firegecko/ff36"
WORK="$ROOT_DIR/build/ff36"
DEPS="$ROOT_DIR/build/ff36-deps"
SRC="$WORK/src"
DIST="$ROOT_DIR/dist"
FF_TAG="v36.0"
# iOS 12.2 minimum: from 12.2 the Swift runtime is in iOS, so the app does
# not carry its own libswiftCore/libswiftFoundation (~30 MB lighter).
IOS_MIN="12.2"
SCHEME="Fennec"
CONFIGURATION="Fennec"
ENGINE="${FF36_ENGINE:-gecko}"
IOS12_APP="$ROOT_DIR/tools/firegecko/ios12-app"
GECKO_SRC="$ROOT_DIR/engine/firefox"
GECKO_DIST="$GECKO_SRC/obj-aarch64-apple-ios/dist"
GV_PRODUCTS="$ROOT_DIR/build/ff36-geckoview/xcode/Release-iphoneos"
HELPER="Reynard Helper.appex"
PB=/usr/libexec/PlistBuddy
# FireGecko's version (same numbering as FireGecko for iOS 15+), shown in
# About and in the IPA's name; the build number is the workflow run.
FIREGECKO_VERSION="${FIREGECKO_VERSION:-$(cat "$ROOT_DIR/tools/firegecko/ff36/VERSION")}"
FIREGECKO_BUILD="${GITHUB_RUN_NUMBER:-1}"
echo "== FireGecko $FIREGECKO_VERSION ($FIREGECKO_BUILD)"
echo "== Engine: $ENGINE"
if [ "$ENGINE" = gecko ] && [ -z "$PREPARE_ONLY" ]; then
	test -f "$GECKO_DIST/bin/XUL" || { echo "No iOS 12 Gecko dist in engine/" >&2; exit 1; }
fi

[ -n "$PREPARE_ONLY" ] || test -d "$DEPS/MozillaAppServices.framework" || {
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
if [ "$ENGINE" = gecko ]; then
	for patch in "$HERE"/gecko-patches/*.patch; do
		echo "== gecko patch $(basename "$patch")"
		git apply --whitespace=nowarn "$patch"
	done
fi
shopt -u nullglob

# The iOS 18 SDK gave UIViewController its own `tab` (UITab): two of
# Firefox 36's view controllers declare a stored `tab` of their own.
for file in Client/Frontend/Browser/TabPeekViewController.swift Client/Frontend/Browser/Tabs/TabMoreMenuViewController.swift; do
	sedi -E \
		-e 's/weak var tab: Tab\?/weak var browserTab: Tab?/' \
		-e 's/(self|wself)\.tab([^A-Za-z0-9_])/\1.browserTab\2/g' \
		-e 's/([^.A-Za-z_])tab\?\./\1browserTab?./g' \
		-e 's/headerView: tabMoreMenuHeader, tab: tab\)/headerView: tabMoreMenuHeader, tab: browserTab)/' \
		-e 's/guard let tab = tab, let url/guard let tab = browserTab, let url/' "$file"
	echo "tab renamed in $file"
done
grep -rl --include='*.swift' 'tpvc\.tab' Client | while read -r file; do
	sedi -E 's/tpvc\.tab([^A-Za-z0-9_])/tpvc.browserTab\1/g' "$file"
	echo "tab renamed (caller) in $file"
done
# WebKit's window.open() callback still returns the new tab's view as a
# WKWebView; with Gecko it is never called (Gecko opens popups itself).
sedi 's/^        return newTab\.webView$/        return nil \/\/ Gecko opens popups itself/' \
	"Client/Frontend/Browser/BrowserViewController/BrowserViewController+WebViewDelegates.swift"
# Its tab preview cloned the tab's WKWebView; tabs hold a GeckoWebView,
# which can't be cloned: the preview shows the tab's screenshot instead.
sedi '/setupWebView(browserTab?.webView)/d' Client/Frontend/Browser/TabPeekViewController.swift

# The iOS 15+ SDK gave UIButton its own subtitleLabel: Firefox 36's Today
# widget declares a stored property of that name, which no longer compiles.
grep -rl 'subtitleLabel' Extensions/Today --include='*.swift' | while read -r file; do
	sedi 's/subtitleLabel/sublabelView/g' "$file"
	echo "subtitleLabel renamed in $file"
done

if [ "$ENGINE" = gecko ]; then
	echo "== FireGecko's Gecko layer"
	FG="$SRC/Client/FireGecko"
	mkdir -p "$FG"
	cp "$HERE"/gecko/*.swift "$FG/"
	# Shared with FireGecko's own iOS 12 interface.
	# BrowserTab, WebApps, Downloads: the web apps' window and the downloads,
	# shared with the light app as they are.
	for file in BrowserTab Diagnostics Downloads GeckoExternalApps GeckoJIT GeckoKeyboardAvoidance GeckoOS GeckoPullToRefresh \
		GeckoWebsiteMode Prompts RuntimePreferences Support WebApps WebResponse+Download; do
		cp "$IOS12_APP/$file.swift" "$FG/"
	done
	cp "$IOS12_APP/GeckoUtils.h" "$IOS12_APP/GeckoUtils.m" "$IOS12_APP/CrashCatcher.h" "$IOS12_APP/CrashCatcher.m" \
		"$IOS12_APP/WebAppPackage.h" "$IOS12_APP/WebAppPackage.m" "$FG/"
	# The Client target is built with -disable-availability-checking (Swift
	# runtime for iOS 12), which makes every `#available` true: on iOS 12,
	# Firefox took the iOS 13 branches and called iOS 13 APIs (crash at
	# launch in traitCollectionDidChange). Check the OS at run time instead.
	# Files also compiled into an app extension (share, today…) keep their
	# `#available`: extensions are built with availability checking and
	# without GeckoOS.
	SHARED_SWIFT="$WORK/shared-with-extensions.txt"
	: > "$SHARED_SWIFT"
	if ! ruby -e 'require "xcodeproj"' 2>/dev/null && ! gem install xcodeproj && [ -n "$PREPARE_ONLY" ]; then
		echo "== xcodeproj unavailable: no extension-shared list (preparation only)"
	else ruby -e '
		require "xcodeproj"
		project = Xcodeproj::Project.open("Client.xcodeproj")
		root = File.dirname(File.expand_path("Client.xcodeproj"))
		client = project.targets.find { |t| t.name == "Client" }
		sources = lambda { |t| t.respond_to?(:source_build_phase) ? t.source_build_phase.files_references.compact.map { |f| f.real_path.to_s rescue nil }.compact : [] }
		app = sources.call(client)
		project.targets.reject { |t| t == client }.flat_map { |t| sources.call(t) }.uniq.each do |path|
			puts path.sub(root + "/", "") if app.include?(path) && path.end_with?(".swift")
		end' > "$SHARED_SWIFT"
	fi
	echo "== $(wc -l < "$SHARED_SWIFT") Client Swift files shared with extensions keep #available"
	grep -rlE --include='*.swift' '#available\(iOS [0-9]+(\.[0-9]+)?, \*\)' Client | grep -vxF -f "$SHARED_SWIFT" | while read -r file; do
		sedi -E \
			-e 's/#available\(iOS ([0-9]+)\.([0-9]+), \*\)/GeckoOS.isAtLeast(\1, \2)/g' \
			-e 's/#available\(iOS ([0-9]+), \*\)/GeckoOS.isAtLeast(\1)/g' "$file"
	done
	if grep -rl --include='*.swift' '#available(' Client | grep -vxF -f "$SHARED_SWIFT"; then
		echo "== #available left in Client (always true with -disable-availability-checking)"; exit 1
	fi
	# The back/forward list and saved tabs still name WebKit's history types:
	# use GeckoWebView's (GeckoBackForwardList / GeckoBackForwardItem).
	grep -rl --include='*.swift' 'WKBackForwardList' Client | while read -r file; do
		sedi -e 's/WKBackForwardListItem/GeckoBackForwardItem/g' -e 's/WKBackForwardList/GeckoBackForwardList/g' "$file"
		echo "history types: $file"
	done
	# Its own name and identifier, next to Firefox from the App Store and
	# FireGecko's light iOS 12 interface (com.1992ade.firegecko.legacy).
	sedi -e "s/^MOZ_BUNDLE_DISPLAY_NAME = .*/MOZ_BUNDLE_DISPLAY_NAME = FireGecko/" \
		-e "s/^MOZ_BUNDLE_ID = .*/MOZ_BUNDLE_ID = com.1992ade.firegecko.legacy/" Client/Configuration/Fennec.xcconfig
	grep -E "^MOZ_BUNDLE_(DISPLAY_NAME|ID)" Client/Configuration/Fennec.xcconfig
	# About: FireGecko's version, like FireGecko for iOS 15+, on Firefox 36's interface.
	python3 - Client/Frontend/Settings/AppSettingsOptions.swift <<'ABOUTPY'
import sys
p = sys.argv[1]
s = open(p).read()
old = '"\\(AppName.longName) \\(VersionSetting.appVersion) (\\(VersionSetting.appBuildNumber))"'
new = '"FireGecko \\(VersionSetting.appVersion) (\\(VersionSetting.appBuildNumber)) for iOS 12 \\u{2014} based on the Firefox 36 interface"'
assert s.count(old) == 1
open(p, "w").write(s.replace(old, new))
ABOUTPY
	grep -n 'based on the Firefox 36 interface' Client/Frontend/Settings/AppSettingsOptions.swift
	# Firefox hides the browser (alpha 0) until its tour is dismissed. FireGecko
	# has no Firefox tour (0006): the browser stayed invisible, a black screen.
	# Mark the tour as seen and show the browser.
	python3 - Client/Frontend/Browser/BrowserViewController.swift <<'INTROPY'
import sys
p = sys.argv[1]
s = open(p).read()
old = "self.view.alpha = (profile.prefs.intForKey(PrefsKeys.IntroSeen) != nil) ? 1.0 : 0.0"
# The FireGecko tour is a fullScreen modal over the browser, so the browser
# need not be blanked behind it; keeping it visible avoids the old black screen.
new = "self.view.alpha = 1.0"
assert s.count(old) == 1
open(p, "w").write(s.replace(old, new))
INTROPY
	grep -n 'self.view.alpha = 1.0' Client/Frontend/Browser/BrowserViewController.swift | head -1

	# FireGecko: a new tab's homepage was lost. Firefox's Tab.loadRequest drops
	# the request when the tab has no webView yet (a background/zombie tab);
	# WebKit rebuilt it from session data, but Gecko has no internal home page,
	# so a configured homepage never loaded. Remember the request as lastRequest
	# so createWebview()/restore() loads it when the Gecko view is created.
	python3 - Client/Frontend/Browser/Tab.swift <<'HOMEPY'
import sys
p = sys.argv[1]
s = open(p).read()
old = """            return webView.load(request)
        }
        return nil
    }
"""
new = """            return webView.load(request)
        }
        // No Gecko view yet (a background or restored tab): keep the request so
        // restore() loads it once createWebview() runs. Without this a new tab's
        // configured homepage was dropped and the tab stayed empty.
        lastRequest = request
        if let url = request.url { self.url = url }
        return nil
    }
"""
assert s.count(old) == 1, "Tab.loadRequest tail not found"
open(p, "w").write(s.replace(old, new))
HOMEPY
	grep -n 'restore() loads it once createWebview' Client/Frontend/Browser/Tab.swift

	# FireGecko: give Gecko the whole screen for fullscreen video. Firefox 36
	# never ran fullscreen with Gecko, so <video> fullscreen stayed boxed inside
	# the toolbars and the zoom ran away with no way back. Add an isGeckoFullScreen
	# state that hides the chrome and expands the content, and restores on exit.
	python3 - Client/Frontend/Browser/BrowserViewController.swift <<'FSPY'
import sys
p = sys.argv[1]
s = open(p).read()

# 1) state flag, next to webViewContainer
a = "    var webViewContainer: UIView!\n"
assert s.count(a) == 1, "webViewContainer decl"
s = s.replace(a, a + "    // FireGecko: a page is in DOM fullscreen (fullscreen <video>): hide the\n    // chrome and let Gecko fill the screen.\n    var isGeckoFullScreen = false\n")

# 2) status bar follows fullscreen
a = "    override var prefersStatusBarHidden: Bool {\n        return false\n    }"
assert s.count(a) == 1, "prefersStatusBarHidden"
s = s.replace(a, "    override var prefersStatusBarHidden: Bool {\n        return isGeckoFullScreen\n    }")

# 3) webViewContainer fills the screen in fullscreen
a = """        webViewContainer.snp.remakeConstraints { make in
            make.left.right.equalTo(self.view)
"""
assert s.count(a) == 1, "webViewContainer constraints"
s = s.replace(a, """        webViewContainer.snp.remakeConstraints { make in
            if self.isGeckoFullScreen {
                make.edges.equalTo(self.view)
                return
            }
            make.left.right.equalTo(self.view)
""")

open(p, "w").write(s)
print("BVC fullscreen state patched")
FSPY
	grep -n 'isGeckoFullScreen' Client/Frontend/Browser/BrowserViewController.swift | head

	# FireGecko's first-run tour: Firefox 36's two-card intro, reworked.
	# Welcome card: drop the Firefox-account buttons (sign up / sign in).
	python3 - Client/Frontend/Intro/IntroScreenWelcomeView.swift <<'WELCOMEPY'
import sys
p = sys.argv[1]
s = open(p).read()
# Welcome subtitle mentions web apps.
old = 'label.text = Strings.CardTextWelcome'
new = 'label.text = fgLocalized("A fast, private browser — and your favourite sites as apps on your Home Screen.", "Un navigateur rapide et privé — et tes sites préférés en apps sur l’écran d’accueil.")'
assert s.count(old) == 1, "welcome subtitle"
s = s.replace(old, new)
# Hide the Firefox-account buttons.
old = """        [titleLabel, subTitleLabelPage1, signUpButton, signInButton, nextButton].forEach {
             bottomHolder.addSubview($0)
        }"""
assert old in s, "welcome forEach"
s = s.replace(old, old + """
        // FireGecko: no Firefox account.
        signUpButton.isHidden = true
        signInButton.isHidden = true""")
open(p, "w").write(s)
print("welcome card patched")
WELCOMEPY
	grep -n 'signUpButton.isHidden = true' Client/Frontend/Intro/IntroScreenWelcomeView.swift

	# Last card: theme (the web app tutorial comes before it), in place of Firefox's "sync your devices"
	# (Firefox account) card.
	python3 - Client/Frontend/Intro/IntroScreenSyncView.swift <<'SYNCPY'
import sys
p = sys.argv[1]
s = open(p).read()

# Title and description -> web apps.
old = 'label.text = Strings.CardTitleFxASyncDevices'
assert s.count(old) == 1
s = s.replace(old, 'label.text = fgLocalized("Pick a theme", "Choisis un thème")')
old = 'label.text = Strings.CardDescriptionFxASyncDevices'
assert s.count(old) == 1
s = s.replace(old, 'label.text = fgLocalized("You can change it any time in Settings, and see this tour again with Settings → Show Tour.", "Tu pourras le changer dans les réglages, et revoir cette visite avec Réglages → Montrer la visite guidée.")')

# A theme picker, declared next to startBrowsingButton.
old = """    private let topContainerView = UIView()"""
assert s.count(old) == 1
s = s.replace(old, """    // FireGecko: pick a theme during the tour (Firefox 36 has no theme card).
    private lazy var themeLabel: UILabel = {
        let label = UILabel()
        label.text = fgLocalized("Theme", "Thème")
        label.textColor = fxTextThemeColour
        label.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        label.textAlignment = .center
        return label
    }()
    private lazy var themeControl: UISegmentedControl = {
        let control = UISegmentedControl(items: [
            fgLocalized("Light", "Clair"),
            fgLocalized("Dark", "Sombre"),
            fgLocalized("Auto", "Auto"),
        ])
        if ThemeManager.instance.systemThemeIsOn {
            control.selectedSegmentIndex = 2
        } else {
            control.selectedSegmentIndex = ThemeManager.instance.currentName == .dark ? 1 : 0
        }
        return control
    }()
    private let topContainerView = UIView()""")

# Add the theme views to the hierarchy and hide the Firefox-account button.
old = """        addSubview(topContainerView)
        addSubview(signUpButton)
        addSubview(startBrowsingButton)
    }"""
assert s.count(old) == 1
s = s.replace(old, """        addSubview(topContainerView)
        addSubview(signUpButton)
        addSubview(themeLabel)
        addSubview(themeControl)
        addSubview(startBrowsingButton)
        // FireGecko: no Firefox account; the button's slot holds the theme picker.
        signUpButton.isHidden = true
    }""")

# Constrain the theme picker in the (hidden) sign-up button's slot and wire it.
old = """        // Sign-up and start browsing button action
        signUpButton.addTarget(self, action: #selector(signUpAction), for: .touchUpInside)
        startBrowsingButton.addTarget(self, action: #selector(startBrowsingAction), for: .touchUpInside)
    }"""
assert s.count(old) == 1
s = s.replace(old, """        themeControl.snp.makeConstraints { make in
            make.bottom.equalTo(signUpButton.snp.bottom)
            make.left.right.equalToSuperview().inset(24)
            make.height.equalTo(40)
        }
        themeLabel.snp.makeConstraints { make in
            make.bottom.equalTo(themeControl.snp.top).offset(-8)
            make.left.right.equalToSuperview().inset(24)
        }
        // Start browsing button action
        startBrowsingButton.addTarget(self, action: #selector(startBrowsingAction), for: .touchUpInside)
        themeControl.addTarget(self, action: #selector(themeChanged), for: .valueChanged)
    }

    @objc private func themeChanged() {
        switch themeControl.selectedSegmentIndex {
        case 1:
            ThemeManager.instance.systemThemeIsOn = false
            ThemeManager.instance.current = DarkTheme()
        case 2:
            ThemeManager.instance.systemThemeIsOn = true
        default:
            ThemeManager.instance.systemThemeIsOn = false
            ThemeManager.instance.current = NormalTheme()
        }
        backgroundColor = fxBackgroundThemeColour
        titleLabel.textColor = fxTextThemeColour
        descriptionLabel.textColor = fxTextThemeColour
        themeLabel.textColor = fxTextThemeColour
    }""")
open(p, "w").write(s)
print("sync card patched")
SYNCPY
	grep -n 'themeControl.addTarget' Client/Frontend/Intro/IntroScreenSyncView.swift
	# Share, tour, account, texts and licenses: every change must apply.
	python3 "$HERE/firegecko-fixes.py" "$SRC"
	# FireGecko's icon in place of Fennec's (same sizes).
	# FireGecko's icon also on the launch screen, in place of Firefox's logo.
	[ -n "$PREPARE_ONLY" ] || for png in Client/Assets/Images.xcassets/splash.imageset/*.png; do
		size="$(sips -g pixelWidth "$png" | awk '/pixelWidth/ {print $2}')"
		sips -z "$size" "$size" "$IOS12_APP/Resources/AppIcon.png" --out "$png" > /dev/null
	done
	[ -n "$PREPARE_ONLY" ] || for png in Client/Assets/Images.xcassets/AppIcon_Developer.appiconset/*.png; do
		size="$(sips -g pixelWidth "$png" | awk '/pixelWidth/ {print $2}')"
		sips -z "$size" "$size" "$IOS12_APP/Resources/AppIcon.png" --out "$png" > /dev/null
	done
	python3 - "$SRC/Client/Client-Bridging-Header.h" <<'BRIDGE'
import sys
path = sys.argv[1]
text = open(path).read()
imports = '#import <GeckoView/IOSBootstrap.h>\n#import "GeckoUtils.h"\n#import "CrashCatcher.h"\n#import "WebAppPackage.h"\n'
text = text.replace("#endif", imports + "\n#endif", 1) if "#endif" in text else text + imports
open(path, "w").write(text)
BRIDGE
	if [ -z "$PREPARE_ONLY" ]; then
		bash "$HERE/build-geckoview.sh"
		ruby -e 'require "xcodeproj"' 2>/dev/null || gem install xcodeproj
		ruby "$HERE/add-gecko-to-project.rb" "$SRC/Client.xcodeproj" "$GV_PRODUCTS" "$GECKO_DIST"
	fi
fi
if [ -n "$PREPARE_ONLY" ]; then
	echo "== source prepared in $SRC"
	exit 0
fi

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
# Fixes to the dependencies' sources (below) are part of the key: bump it when
# they change.
CARTHAGE_FIXES=3
CARTHAGE_KEY="$( (cat Cartfile.resolved "$CARTHAGE_XCCONFIG"; echo "fixes $CARTHAGE_FIXES") | shasum | cut -c1-16)"
if [ -f "$CARTHAGE_CACHE/key" ] && [ "$(cat "$CARTHAGE_CACHE/key")" = "$CARTHAGE_KEY" ]; then
	echo "Carthage dependencies from cache ($CARTHAGE_KEY)"
	mkdir -p Carthage
	cp -R "$CARTHAGE_CACHE/Build" Carthage/
	# Checkouts are still needed (shavar-prod-lists for the content blocker).
	carthage checkout
else
	carthage checkout
	# sentry-cocoa 4.4.3 gets std::terminate_handler / std::set_terminate through
	# other libc++ headers, which Xcode 16's no longer include: add <exception>.
	SENTRY_CPP=Carthage/Checkouts/sentry-cocoa/Sources/SentryCrash/Recording/Monitors/SentryCrashMonitor_CPPException.cpp
	if [ -f "$SENTRY_CPP" ] && ! grep -q '#include <exception>' "$SENTRY_CPP"; then
		{ echo '#include <exception>'; cat "$SENTRY_CPP"; } > "$SENTRY_CPP.tmp" && mv "$SENTRY_CPP.tmp" "$SENTRY_CPP"
	fi
	# Its SentryCrashMachineContext.c uses ucontext64_t, which the new SDK only
	# declares in <sys/_types/_ucontext64.h>: include it after the file's own.
	SENTRY_CONTEXT=Carthage/Checkouts/sentry-cocoa/Sources/SentryCrash/Recording/Tools/SentryCrashMachineContext.c
	if [ -f "$SENTRY_CONTEXT" ] && ! grep -q '_ucontext64.h' "$SENTRY_CONTEXT"; then
		awk -v last="$(grep -n '^#include' "$SENTRY_CONTEXT" | tail -n 1 | cut -d: -f1)" \
			'{ print } NR == last { print "#include <sys/_types/_ucontext64.h>" }' \
			"$SENTRY_CONTEXT" > "$SENTRY_CONTEXT.tmp" && mv "$SENTRY_CONTEXT.tmp" "$SENTRY_CONTEXT"
	fi
	# Some projects (telemetry-ios) run "/usr/local/bin/carthage copy-frameworks"
	# in a build phase; on the arm64 runners Homebrew puts carthage in
	# /opt/homebrew/bin: point those phases at the carthage this build uses.
	CARTHAGE_PATH="$(command -v carthage)"
	grep -rl --include=project.pbxproj '/usr/local/bin/carthage' Carthage/Checkouts 2>/dev/null | while read -r pbx; do
		sedi "s#/usr/local/bin/carthage#$CARTHAGE_PATH#g" "$pbx"
		echo "carthage path fixed in $pbx"
	done
	XCODE_XCCONFIG_FILE="$CARTHAGE_XCCONFIG" carthage build --platform iOS --use-xcframeworks \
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
# application-services' versions of SwiftProtobuf and SwiftKeychainWrapper
# replace Carthage's (Firefox 36 resolves older ones): one copy of each module.
cp -R "$DEPS/MozillaAppServices.framework" "$DEPS/SwiftProtobuf.framework" \
	"$DEPS/SwiftKeychainWrapper.framework" Carthage/Build/iOS/
cp "$DEPS/sdk_generator.sh" ./sdk_generator.sh
ls Carthage/Build/iOS

# carthage copy-frameworks is called by an absolute Intel Homebrew path.
sedi "s#/usr/local/bin/carthage#$CARTHAGE#g" Client.xcodeproj/project.pbxproj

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
// The Fennec configuration is a debug build: build it optimized and in one
// binary, lighter and faster on an iPhone 5s.
SWIFT_OPTIMIZATION_LEVEL = -O
GCC_OPTIMIZATION_LEVEL = s
ENABLE_DEBUG_DYLIB = NO
ENABLE_TESTABILITY = NO
DEBUG_INFORMATION_FORMAT = dwarf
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

# The Fennec scheme builds the Client target, whose product isn't named
# after the scheme: take the app the build made, whatever its name.
APP_BUILT="$(find "$WORK/dd/Build/Products" -maxdepth 2 -path '*-iphoneos/*.app' -type d | head -n 1)"
if [ -z "$APP_BUILT" ]; then
	echo "== no .app in the build products:"
	find "$WORK/dd/Build/Products" -maxdepth 2
	exit 1
fi
APP_NAME="$(basename "$APP_BUILT")"
# No framework newer than iOS 12 may be linked strongly (it would not load).
APP_BIN="$APP_BUILT/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_BUILT/Info.plist")"
xcrun otool -l "$APP_BIN" | awk '/cmd LC_LOAD_DYLIB$/ {strong=1} /cmd LC_LOAD_WEAK_DYLIB$/ {strong=0} /name / && strong {print $2}' > "$WORK/strong-libs.txt"
if grep -E "/(SwiftUI|WidgetKit|BackgroundTasks|Combine|UniformTypeIdentifiers|CryptoKit|LinkPresentation)\.framework/" "$WORK/strong-libs.txt"; then
	echo "== iOS 13+ framework linked strongly: the app would not launch on iOS 12"; exit 1
fi
echo "== no iOS 13+ framework linked strongly"
APP_EXEC="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_BUILT/Info.plist")"
echo "== built $APP_NAME (executable $APP_EXEC)"
PAYLOAD="$WORK/Payload"
mkdir -p "$PAYLOAD"
cp -R "$APP_BUILT" "$PAYLOAD/"
APP="$PAYLOAD/$APP_NAME"
# FireGecko's version in the app and its extensions (they must match).
find "$APP" -maxdepth 3 -path '*.appex/Info.plist' | while read -r plist; do
	$PB -c "Set :CFBundleShortVersionString $FIREGECKO_VERSION" -c "Set :CFBundleVersion $FIREGECKO_BUILD" "$plist"
done
$PB -c "Set :CFBundleShortVersionString $FIREGECKO_VERSION" -c "Set :CFBundleVersion $FIREGECKO_BUILD" "$APP/Info.plist"
$PB -c "Set :MinimumOSVersion $IOS_MIN" "$APP/Info.plist"
# With iOS 12.2 minimum, iOS's own Swift runtime is used.
for lib in libswiftCore.dylib libswiftFoundation.dylib; do
	if [ -f "$APP/Frameworks/$lib" ]; then rm -f "$APP/Frameworks/$lib"; echo "== removed $lib (in iOS from 12.2)"; fi
done
# Frameworks built for 12.0 (GeckoView, deps) load @rpath/libswiftCore.dylib:
# iOS's copy in /usr/lib/swift must be on the app's search path.
if ! xcrun otool -l "$APP/$APP_EXEC" | grep -A2 LC_RPATH | grep -q ' /usr/lib/swift '; then
	xcrun install_name_tool -add_rpath /usr/lib/swift "$APP/$APP_EXEC"
fi
xcrun otool -l "$APP/$APP_EXEC" | grep -A2 LC_RPATH | awk '/ path /{print "rpath", $2}'
echo "== version $($PB -c 'Print :CFBundleShortVersionString' "$APP/Info.plist") ($($PB -c 'Print :CFBundleVersion' "$APP/Info.plist"))"

if [ "$ENGINE" = gecko ]; then
	echo "== Gecko in the app"
	mkdir -p "$APP/Frameworks" "$APP/PlugIns"
	rm -rf "$APP/Frameworks/GeckoView.framework"
	cp -R "$GV_PRODUCTS/GeckoView.framework" "$APP/Frameworks/"
	cp -R "$GV_PRODUCTS/$HELPER" "$APP/PlugIns/"
	GECKO_DIST="$GECKO_DIST" GECKO_SRC="$GECKO_SRC" TARGET_BUILD_DIR="$PAYLOAD" \
		WRAPPER_NAME="$APP_NAME" CODE_SIGNING_ALLOWED=NO \
		sh "$ROOT_DIR/browser/Scripts/AddGecko.sh" > /dev/null
	python3 "$HERE/patch-gecko-scripts.py" "$APP/Frameworks/GeckoView.framework/Frameworks"
	# Back-deployed Swift concurrency runtime (iOS < 15).
	cp "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift-5.5/iphoneos/libswift_Concurrency.dylib" \
		"$APP/Frameworks/"
	SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
	xcrun --sdk iphoneos clang -arch arm64 -isysroot "$SDK" -miphoneos-version-min=12.0 -Os \
		"$ROOT_DIR/browser/Reynard/JIT/Unsandboxed/ptrace_jit.c" -o "$APP/jb_ptrace_jit"
	chmod 0755 "$APP/jb_ptrace_jit"
	# The app behind each web app's Home Screen icon (WebAppPackage.m).
	xcrun --sdk iphoneos clang -arch arm64 -isysroot "$SDK" -miphoneos-version-min=12.0 -Os -fobjc-arc \
		-framework UIKit -framework Foundation \
		"$IOS12_APP/webapp-launcher/main.m" -o "$APP/WebAppLauncher"
	chmod 0755 "$APP/WebAppLauncher"
	xcrun ibtool --compile "$APP/WebAppLauncher.storyboardc" "$IOS12_APP/webapp-launcher/WebAppLauncher.storyboard" \
		--minimum-deployment-target 12.0
	BUNDLE_ID="$($PB -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
	$PB -c "Set :CFBundleIdentifier $BUNDLE_ID.Helper" "$APP/PlugIns/$HELPER/Info.plist"
	# com.apple.ar.viewer only exists from iOS 13 (see build-ios12-app.sh).
	$PB -c "Set :NSExtension:NSExtensionPointIdentifier com.apple.share-services" "$APP/PlugIns/$HELPER/Info.plist"
	for plist in "$APP/PlugIns/$HELPER/Info.plist" "$APP/Frameworks/GeckoView.framework/Info.plist"; do
		$PB -c "Set :MinimumOSVersion $IOS_MIN" "$plist" 2>/dev/null || $PB -c "Add :MinimumOSVersion string $IOS_MIN" "$plist"
	done
	HELPER_EXEC="$($PB -c 'Print :CFBundleExecutable' "$APP/PlugIns/$HELPER/Info.plist")"
	for binary in "$APP/Frameworks/GeckoView.framework/GeckoView" "$APP/PlugIns/$HELPER/$HELPER_EXEC" \
		"$APP/Frameworks/libswift_Concurrency.dylib"; do
		xcrun vtool -set-build-version ios 12.0 18.0 -replace -output "$binary.tmp" "$binary" && mv "$binary.tmp" "$binary"
	done
	chmod +x "$APP/PlugIns/$HELPER/$HELPER_EXEC"

	echo "== symbol map $SCHEME $(xcrun dwarfdump --uuid "$APP/$APP_EXEC" | awk '{print $2}' | head -1)"
	xcrun nm -n --defined-only "$APP/$APP_EXEC" | awk '$2 ~ /^[tT]$/ {print $1, $3}' | grep -i "gecko" \
		| xcrun swift-demangle --simplified | sed 's/^/symbol /' || true

	# Also strchrnul (libSystem from iOS 16; SQLCipher's configure finds it in
	# the new SDK): "Symbol not found: _strchrnul" at launch.
	IOS13_ONLY='^(___chkstk_darwin|_objc_opt_(self|class|new|isKindOfClass|respondsToSelector)|_strchrnul)$'
	MISSING=""
	while read -r file; do
		if file "$file" | grep -q 'Mach-O'; then
			for symbol in $(xcrun nm -u "$file" 2>/dev/null | grep -E "$IOS13_ONLY"); do
				MISSING="$MISSING ${file#"$APP"/}:$symbol"
			done
		fi
	done < <(find "$APP" -type f)
	if [ -n "$MISSING" ]; then
		echo "error: these binaries need functions missing on iOS 12:$MISSING"
		exit 1
	fi
	echo "No binary needs ___chkstk_darwin, objc_opt_* or strchrnul from iOS."
fi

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
BUNDLE_ID="$($PB -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
BASE_ID="$BUNDLE_ID"
# Firefox's keychain group is <MozDevelopmentTeam>.<bundle id> (AppInfo.swift).
TEAM="$($PB -c 'Print :MozDevelopmentTeam' "$APP/Info.plist" 2>/dev/null || true)"
ENTITLEMENTS="$WORK/app.entitlements"
python3 - "$ENTITLEMENTS" "$BUNDLE_ID" "$BASE_ID" "$ENGINE" "$IOS12_APP/FireGecko.entitlements" "$TEAM" <<'ENT'
import plistlib, sys
out, bundle_id, base_id, engine, firegecko, team = sys.argv[1:]
ent = {}
if engine == "gecko":
    with open(firegecko, "rb") as f:
        ent = plistlib.load(f)
ent["application-identifier"] = bundle_id
ent["com.apple.security.application-groups"] = ["group." + base_id]
ent["keychain-access-groups"] = [team + "." + base_id if team else base_id]
with open(out, "wb") as f:
    plistlib.dump(ent, f)
ENT
cat "$ENTITLEMENTS"
EXT_ENTITLEMENTS="$WORK/extension.entitlements"
python3 - "$EXT_ENTITLEMENTS" "$BASE_ID" "$TEAM" <<'ENT'
import plistlib, sys
out, base_id, team = sys.argv[1:]
with open(out, "wb") as f:
    plistlib.dump({"com.apple.security.application-groups": ["group." + base_id],
                   "keychain-access-groups": [team + "." + base_id if team else base_id]}, f)
ENT
# Lighter app: no local symbols in the binaries (the symbol map above was
# taken before). Crash reports are symbolized from the build's symbol map.
echo "== app before strip: $(du -sm "$APP" | cut -f1) MB"
find "$APP" -type f | while read -r f; do
	if file "$f" | grep -q Mach-O; then xcrun strip -x "$f" 2>/dev/null || true; fi
done
echo "== app after strip: $(du -sm "$APP" | cut -f1) MB"
find "$APP" -type f \( -name '*.dylib' -o -name XUL \) -exec ldid -S {} \;
find "$APP/Frameworks" -maxdepth 1 -name '*.framework' | while read -r fw; do
	ldid -S "$fw/$(basename "$fw" .framework)"
done
find "$APP/PlugIns" -maxdepth 1 -name '*.appex' 2>/dev/null | while read -r ext; do
	exec_name="$($PB -c 'Print :CFBundleExecutable' "$ext/Info.plist")"
	if [ "$(basename "$ext")" = "$HELPER" ]; then
		ldid -S"$ROOT_DIR/browser/Helper/Entitlements/Reynard-Helper.private.entitlements" "$ext/$exec_name"
	else
		ldid -S"$EXT_ENTITLEMENTS" "$ext/$exec_name"
	fi
done
if [ -f "$APP/jb_ptrace_jit" ]; then
	ldid -S"$ROOT_DIR/browser/Reynard/JIT/Unsandboxed/ptrace_jit.entitlements" "$APP/jb_ptrace_jit"
fi
if [ -f "$APP/WebAppLauncher" ]; then
	# FireGecko puts each web app's identifier in place of this one: it must
	# be in the signature.
	ldid -Icom.1992ade.firegecko.webapp.000000000000 -S"$IOS12_APP/webapp-launcher/launcher.entitlements" "$APP/WebAppLauncher"
	[ "$(LC_ALL=C grep -ac 'com.1992ade.firegecko.webapp.000000000000' "$APP/WebAppLauncher")" -ge 1 ]
	codesign -dvv "$APP/WebAppLauncher" 2>&1 | grep '^Identifier=com.1992ade.firegecko.webapp.000000000000$'
fi
ldid -S"$ENTITLEMENTS" "$APP/$APP_EXEC"
echo "== size of the app's parts (MB)"
(cd "$APP" && du -sm * Frameworks/* PlugIns/* 2>/dev/null | sort -rn | head -n 30)

# FireGecko for iOS 12 (the light app's identifier: installed over it, it
# keeps its Gecko profile and web apps).
if [ "$ENGINE" = gecko ]; then OUTPUT="$DIST/FireGecko-$FIREGECKO_VERSION-iOS12-Jailbreak-AppSync.ipa"; else OUTPUT="$DIST/Firefox36-webkit-iOS12-Jailbreak-AppSync.ipa"; fi
rm -f "$OUTPUT"
(cd "$WORK" && zip -qry "$OUTPUT" Payload)
ls -la "$OUTPUT"
