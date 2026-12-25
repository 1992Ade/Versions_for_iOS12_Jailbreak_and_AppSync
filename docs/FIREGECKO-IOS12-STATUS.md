# FireGecko for iOS 12: status and handover (2026-12-23)

> **Workflows (2026-12-25):** FireGecko for iOS 12 now has a single workflow, `.github/workflows/ff36.yml` ("FireGecko (iOS 12)"): Swift syntax check on `ff36-wip`; on `main`, the cached iOS 12 Gecko engine (stages through the reusable `build-gecko.yml`) then the app and the `firegecko-ios12` release. `firegecko-ios12.yml`, `ff36-swift-syntax.yml` and `ios12-diagnostics.yml` were removed (the symbolize/audit tools stay in `tools/`). Older mentions below are history.


This note records where the work stands, so that the next session can pick it up without the chat history. The work is in the repo **1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync**, branch `main` (moved from the `firegecko` branch on 2026-12-23: the other apps of `main`, `TrollBox/` and `ViPER/`, are no longer worked on there). FireGecko's files are `app/`, `browser/`, `engine/`, `patches/`, `tools/` and `docs/FIREGECKO-*`; its workflows (`firegecko-ios12.yml`, `ff36.yml`, `ios12-diagnostics.yml`, `build-gecko.yml`) only start for those paths, and `build.yml` (the release of the other apps) ignores them. Caches are per branch: the first Gecko build on `main` is a cold one (no dist or sccache from `firegecko`). The FireGecko TrollStore app (iOS 15+) is in **1992Ade/firegecko** (`main`, release 1.7.3 "latest"). It is the reference for the engine and interface fixes.

Working rules with the user:
- Reply in French.
- Don't commit after every change: batch the commits with the big builds.
- Follow each build to the end.
- Push and publish a release only when asked.

Test device: iPhone 5s (iPhone6,2), iOS 12.5.8, jailbreak with AppSync Unified.

There are two tracks:
1. **The light FireGecko v12**: our own small interface (`tools/firegecko/ios12-app/`) on the Gecko engine. It is built and waiting for a device test.
2. **Firefox 36 + Gecko**: Firefox for iOS 36.0 (the last version for iOS 12, the one the App Store installs) with Gecko in place of WebKit and the TrollStore interface fixes. The user chose it: "ok le 1 complet". It is being compiled.

---

## 1. The light FireGecko v12 (`tools/firegecko/ios12-app/`)

Workflow: `.github/workflows/firegecko-ios12.yml`. The engine build (job `build-gecko.yml`, 1 h with sccache, 5 h cold) is cached under `gecko-dist-ios12-<hash of patches/** and the Gecko scripts>`. The app is built by `build-ios12-app.sh` and its output is `dist/FireGecko-<version>-Jailbreak-AppSync.ipa`.

### To test now
Run **51193797114** (version 1.7.3) passed. Its artifact is `FireGecko-Jailbreak-AppSync.ipa`: https://github.com/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync/actions/runs/51193797114
- App UUID D544CFA7-4E3F-3BC3-B4EA-C5130CE46172. Symbol maps are in the log (`== symbol map`).
- Checks: 0 strong imports missing on iOS 12. No `___chkstk_darwin` / `objc_opt_*`. No static Swift objects. CoreHaptics is missing on iOS 12 but weak-linked, so that is fine.
- It contains the fix for the last crash: `abort()` in `free` in `GeckoEventDispatcherWrapper.activate()`.

### How the build reaches iOS 12
- Gecko is built with `GECKO_IOS_TARGET=12.0`, Xcode 16.4, on macos-15.
- GeckoView, the Reynard Helper extension and the app are compiled **for iOS 12** (since e1cfe632) with `-Xfrontend -disable-availability-checking -Xllvm -sil-disable-pass=object-outliner`. The back-deployed `libswift_Concurrency.dylib` is embedded, and `vtool` sets minos to 12.0.
  - Before that, they were compiled for iOS 13, so the code expected the Swift 5.1 runtime while iOS 12 has 5.0. That gave abort-in-free crashes.
- `chkstk_darwin.s` and `objc_opt_compat.c` are linked into each binary. The build fails if a binary imports `___chkstk_darwin` or `objc_opt_*`.
- `check-ios12-symbols.py` compares the imports with the `.tbd` files of iPhoneOS12.4.sdk (theos/sdks).

### Crashes found on the device and their fixes (in order)
1. dyld `___chkstk_darwin` missing. Fixed with a ret-only stub.
2. libplatform "Invalid options" (mozjemalloc `OS_UNFAIR_LOCK_ADAPTIVE_SPIN`). Fixed in `patches/memory/build/Mutex.h.patch`.
3. `abort` in `free` in `GeckoJIT.init` (`DispatchQueue(label:)`). Fixed with NSLock plus `DispatchQueue.global`.
4. `abort` in `free` in `GeckoEventDispatcherWrapper.activate()`. Fixed by compiling the Swift for iOS 12 (above). Confirmed on the device (2026-12-23): launch goes further.
5. Unrecognized selector `+[UITextInteraction textInteractionForMode:]` (XUL, `GeckoEditableSupport.mm`, called from `BrowserTab.didMoveToWindow()` at launch). iOS 12 has a *private* `UITextInteraction` class without this method, so the symbol check passed. Fixed: the text interactions are only created from iOS 13 (`@available`); below that they are nil (typing still works through UITextInput; no native selection handles/loupe). **Waiting for the device test.**
   - Lesson: the symbol check can't see Objective-C selectors that iOS 12 lacks; other such crashes are possible.
6. `+[NSArray arrayWithObjects:count:]` with nil (12:15 crash): `nsWindow.mm` built `@[editable, readOnly]` from the now-nil text interactions. Fixed (array without the nil ones). **Waiting for the device test.**

7. **0xdead10cc** (15:12, after a Google search, app in the background): SpringBoard killed the suspended app for holding locks on "system files": `/var/mobile/Library/Application Support/.mozilla/firefox/<profile>/.parentlock` and an IndexedDB sqlite. The Gecko profile is under `/var/mobile` (the unsandboxed app's NSHomeDirectory), outside any app container. First steps: a background task on `applicationDidEnterBackground` (as Reynard's SessionManager) and a launch line giving HOME / NSHomeDirectory / the app's data container, to decide where the profile must go (likely the app's own data container, passed to Gecko). **Open.**

- **First Gecko build on main (run 51349265501, 2026-12-23)**: stage 1/3 compiled 5 h 20 min, then its checkpoint wasn't saved: `No space left on device` while the cache action re-packed `firefox.tar.zst` (6.8 GB) next to the 26.8 GB tree (the step still shows success: a failed cache save is only a warning). Stage 2/3 got no runner anyway. Fixed in `build-gecko.yml`: the tree is deleted right after the checkpoint archive, before the save (`df -h` printed).

8. **dyld abort in `GeckoRefreshScrollView.startBounce()`** (2026-12-24 01:12, pull to refresh on Google): lazy binding of `CAFrameRateRange.init` (QuartzCore overlay, iOS 15). Root cause: Swift here is built with `-disable-availability-checking` (added 2026-12-22 so the code fits iOS 12's Swift runtime), which makes **every `#available` true**: the compiler drops the check. It also meant `configureUnsandboxedAppDataDirectories()` (Reynard's: Gecko profile in `Caches/<bundle id>/.mozilla/firefox` below iOS 14 when unsandboxed) never ran, so the profile was in `/var/mobile/Library/Application Support/.mozilla` (see 7). Fixed: `GeckoOS.isAtLeast()` (run-time `ProcessInfo` check) replaces the 4 `#available` of the app; the build refuses `#available` in the app, `browser/GeckoView` and `browser/Helper` Swift. The diagnostic line "home:" showed HOME=/var/mobile, no data container; a "profile:" line now gives MOZ_APP_DATA. **Waiting for the device test** (the old profile under Application Support is no longer used: data, tabs and logins from earlier tests are not carried over).

### Strategy against crashes (2026-12-23)
1. **Selector audit, before any device test.** `tools/audit/ios12_selectors.py` lists the Objective-C selectors the IPA's binaries reference (`__objc_selrefs`) that no header of the iOS 12.4 SDK declares (theos/sdks headers), split into A (declared by the newer theos SDK, 16.5: public API newer than iOS 12) and B (in no header), and greps our sources for each call with a guard hint. It runs on Ubuntu as job "iOS 12 selector audit" after each IPA (artifact `ios12-selector-audit`), or on demand via `tools/audit/request.env` (workflow `ios12-diagnostics.yml`). Read list A: a call that runs on an iPhone 5s and isn't guarded must be fixed. The first audit (build 51303771980) gave, besides false positives (generic names, our own methods, Swift/JS matches) and hardware the 5s doesn't have (game controllers, CoreHaptics, pointer, hardware keyboard `UIKey`): the WebRTC camera capturer (`connectedScenes`/`windowScene` unguarded → now iOS 13 only) and the CA snapshot (`+[CARenderer rendererWithMTLTexture:options:]` → `respondsToSelector:` check). Known limit: LIEF reads no method lists, so our own methods aren't subtracted.
2. **Crash catcher in the app** (`CrashCatcher.h/.m`, `CrashReport.swift`), installed first in `main.swift` before Gecko:
   - every Objective-C exception is written at once with name, **reason** (the crash reports lack it) and stack as image + offset + UUID (`objc_setExceptionPreprocessor` + uncaught handler);
   - breadcrumbs: the launch steps (main, GeckoJIT, GeckoRuntime.main, didFinishLaunching, browser, tab session open/setActive/setFocused...) written as they happen; a clean exit is marked at background/termination;
   - files in `Caches/FireGeckoCrash/` and `/var/mobile/Documents/FireGecko/` (Filza);
   - native crashes too (signal handler: signal, faulting address, pc/lr and stack as image + offset), the app's image load addresses at launch, and per-tab steps (tab id, new/select/close, load, page start/stop, content process crash);
   - next launch: if the previous run died (uncaught exception, or no clean exit), a screen shows the report **before the browser starts**, with Copy / Share / Continue, so a crash at launch can still be read. One line also goes to the diagnostic journal.

### Symbolizing a crash (no macOS runner needed)
The IPA's XUL and app binary are stripped. Workflow `.github/workflows/ios12-diagnostics.yml` (Ubuntu, job `symbolize`): edit `tools/symbolize/request.env` (`RUN_ID`, `ARTIFACT`, `LOOKUPS="Frameworks/XUL:<offset> FireGecko:<offset>"`, offset = address minus load address, decimal or hex) and push it on `main`. It prints the nearest exported symbol and, with `tools/symbolize/disasm.py`, the instructions before the address with the Objective-C selectors used (an unknown selector names the iOS 13+ API at fault).

The symbol check had also found these, fixed before any device crash:
- `objc_opt_*`;
- CoreHaptics, now `-weak_framework`;
- `__AVPlayerLayerView`, now `weak_import`, with fullscreen video off below iOS 13;
- about 80 unguarded iOS 13–17 APIs in Gecko, guarded with iOS 12 fallbacks (see `patches/`).

### Reading a crash report
Take the address minus the image's load address, then find the nearest symbol below it in the `== symbol map <binary> <UUID>` section of the build log. Check that the UUID matches the report's.

---

## 2. Firefox 36 + Gecko (`tools/firegecko/ff36/`)

Workflow: `.github/workflows/ff36.yml`. It is a single macOS job, because GitHub's macOS runners are scarce. It triggers on pushes to `tools/firegecko/ff36/**` and on workflow_dispatch with the input `engine` = gecko | webkit. `cancel-in-progress: true`, so **a push under `tools/firegecko/ff36/` cancels the running build**. The `FireGecko for iOS 12` workflow ignores these paths.

The job's steps:
1. Install the tools: Xcode 16.4, Python 3.9, Node 16, Ruby 3.3 with the xcodeproj gem, gyp-next, ninja, carthage, ldid, tclsh.
2. Restore the iOS 12 Gecko dist from the cache of the iOS 12 workflow (same key, `fail-on-cache-miss`).
3. **application-services v80.0.1** (`build-appservices.sh`), cached in `build/ff36-deps` under the key `ff36-appservices-v80-<hash of the script>`.
   - Firefox 36's Rust library (history, bookmarks, logins, Firefox account, Glean). Mozilla only shipped it prebuilt, with binary `.swiftmodule` files and no `.swiftinterface`, which Xcode 16 can't import. So it is rebuilt from source:
     - Rust 1.52.1 (`rust-toolchain` rewritten), NSS 3.65, SQLCipher 4.4.0;
     - **arm64 device only**, iOS 12.0.
   - Patches applied to Mozilla's scripts by the script:
     - `TARGET_ARCHS` / `LIBS_ARCHS` / `IOS_TRIPLES` cut to arm64;
     - `IOS_MIN_SDK_VERSION=12.0`;
     - the lipo step replaced by a copy;
     - the x86_64-only NSS libraries removed;
     - NSS built with `-Ddisable_werror=1` (Xcode 16 clang warnings);
     - SQLCipher without `-fembed-bitcode`.
   - SwiftProtobuf 1.14.0 is built with xcodebuild, then `MozillaAppServices.xcodeproj` (scheme MozillaAppServices) is built. Its own phases call cargo and Glean's `sdk_generator.sh` (glean_parser 3.2.0 in a venv).
4. **Firefox 36** (`build-ff36.sh`):
   - clones firefox-ios `v36.0` and applies `patches/*.patch` (Xcode 16 fixes, empty for now) and, in Gecko mode, `gecko-patches/*.patch`;
   - **Carthage**: Mozilla's `Cartfile.resolved` without application-services, swift-protobuf, KIF, MappaMundi and A-Star. Built with `--use-xcframeworks` and `XCODE_XCCONFIG_FILE` (iOS 12, no warnings as errors), then the device slice is copied to `Carthage/Build/iOS`. Cached in `build/ff36-carthage`;
   - the user scripts are built with webpack (`npm run build`, Node 16), and the content blocker lists with `swift run` in ContentBlockerGen;
   - `/usr/local/bin/carthage` in the pbxproj is replaced by the real path;
   - xcodebuild builds scheme **Fennec**, configuration Fennec, iphoneos arm64, iOS 12. The output is `build/ff36/xcodebuild.log`, uploaded as artifact `ff36-logs`.
5. Output: `dist/Firefox36-<engine>-iOS12-Jailbreak-AppSync.ipa`, signed with ldid.

### Gecko mode (the default)
- `gecko/GeckoWebView.swift`: the TrollStore GeckoWebView (`firegecko/app/GeckoEngine/GeckoWebView.swift`) adapted to Firefox 36 and iOS 12. It has no WebEngine; it uses `PromptPresenter` and Firefox 36's JS helpers (no-ops), `createPDF` and `pauseAllMediaPlayback`.
  - Firefox 36 observes WKWebView's **ObjC key paths**, so the properties are `@objc(URL) url` and `@objc loading`, with `isLoading` computed.
- `gecko/BrowserViewController+Gecko.swift`: replaces Firefox 36's WKNavigationDelegate / WKUIDelegate. It covers:
  - allowed schemes, and the Telegram link → app (`GeckoExternalApps`);
  - other schemes opened in their apps;
  - didCommit → `updateUIForReaderHomeStateForTab` (switching between home and a page);
  - didFinish → `navigateInTab(.finishedNavigation)`, which records history;
  - popups → `addPopupForParentTab`;
  - window close, content process crash;
  - context menu (new tab, private tab, copy);
  - downloads: for now an "Open in Safari" alert.
- `gecko/FireGeckoStartup.swift`: profile in Caches when unsandboxed below iOS 14, GeckoJIT, memory warning. `main.swift` calls `GeckoRuntime.main(… appDelegateClass:)`.
- `gecko/FireGeckoSettings.swift`: Settings › Support › **Diagnostic Journal** (`DiagnosticsViewController`).
- `gecko-patches/0001-gecko-web-view.patch` (Tab.swift, TabManager.swift, BrowserViewController.swift, WebViewDelegates, main.swift, AppDelegate.swift):
  - `TabWebView: GeckoWebView`;
  - `webView: TabWebView?`;
  - back/forward lists are `GeckoBackForwardItem`;
  - navigations are typed `NSObject` (WKNavigation or GeckoNavigation);
  - `===` comparisons;
  - `tabManager[GeckoWebView]`;
  - the desktop site is passed to Gecko (`prefersDesktopSite`);
  - **session restore**: the tab reopens on its current page, because Gecko doesn't serve `internal://local/sessionrestore`;
  - `currentWebView()` returns nil, so the WebKit content blocker is off.
- `gecko-patches/0002-firegecko-interface.patch`: green → yellow progress bar (URLBarView), and the journal entry in AppSettingsTableViewController.
- `build-ff36.sh` also does the following, in Gecko mode:
  - copies the Gecko layer files from `tools/firegecko/ios12-app/`: Diagnostics, GeckoExternalApps, GeckoJIT, GeckoPullToRefresh, GeckoWebsiteMode, Prompts, RuntimePreferences, Support, GeckoUtils.h/.m. They go into `Client/FireGecko/`, with `IOSBootstrap.h` and `GeckoUtils.h` added to the bridging header;
  - sets name **FireGecko**, identifier **com.1992ade.firegecko.ff36** (next to Firefox and the light v12) and FireGecko's icon (`AppIcon_Developer`);
  - runs `build-geckoview.sh` (GeckoView.framework and helper, built as in build-ios12-app.sh);
  - runs `add-gecko-to-project.rb` (xcodeproj gem), which adds the sources, GeckoView, XUL, Gecko's libraries, the Swift flags for iOS 12 and the rpath to the Client target;
  - packages GeckoView.framework, the helper (`com.apple.share-services`, minos 12), AddGecko.sh (Gecko resources), libswift_Concurrency and jb_ptrace_jit. It prints the symbol map, checks for chkstk/objc_opt, and runs the iOS 12 symbol check;
  - signs with ldid using FireGecko.entitlements plus the app group `group.<id>` and the keychain group `<MozDevelopmentTeam>.<id>` (AppInfo.swift).

### Where it stands
- Run 51196345150 failed in NSS (`-Werror`). Fixed.
- Run 51198660777 got NSS built, then failed at the lipo of x86_64 libraries. Fixed.
- Then SQLCipher bitcode was removed.
- Run 51284979941 (commit "SQLCipher without bitcode", rerun after a runner shortage) built NSS, SQLCipher and SwiftProtobuf, then failed in 2 s in the MozillaAppServices cargo phase. Mozilla's `xc-universal-binary.sh` and `xc-cargo.sh` call `~/.cargo/bin/cargo`, but on macos-15 rustup comes from Homebrew (`/opt/homebrew/opt/rustup/bin`). Fixed: `build-appservices.sh` writes the real cargo path (and `RUSTUP_HOME`/`CARGO_HOME`/`HOME`) into both scripts, and on failure prints the error lines and the last 120 lines of `appservices-build.log` (the grep filter used to hide them).
- Run 51291975632 (attempt 3, after two runner shortages) then failed linking the host build scripts (`syn`, `proc-macro2`): Xcode 15+'s linker rejects Rust 1.52's rlibs ("archive member 'lib.rmeta' not a mach-o file"). Fixed: cargo gets `CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER` = a wrapper running `cc -Wl,-ld_classic` (host only; the iOS staticlib isn't linked by cargo). If Xcode 16.4 ever lacks `-ld_classic`, the script stops early at its test link.
- Run 51299233533 attempt 5: `-ld_classic` rejects them too ("archive member 'lib.rmeta' … is not mach-o"). Replaced: the host linker is now a wrapper (`host-cc-strip-rmeta.sh`) that links copies of the rlibs without their `lib.rmeta` member (rustc keeps reading the originals), with the default linker. Rust stays at 1.52.1.
- Run 51464021806 (attempt 2, 2026-12-24): the linker wrapper works (host tools link, uniffi-bindgen runs). Next stop: `protoc: command not found` in MozillaAppServices' Xcode build rule (`protoc --swift_out` on its .proto files). Fixed: `protobuf` from Homebrew, and `protoc-gen-swift` built from the same swift-protobuf checkout as the framework (1.14.0; `swift build`, else `xcodebuild`), put first in PATH.
- Run 51475226186 (attempt 2): protoc works. Next stop: `Build input file cannot be found: …/MozillaAppServices/Generated/Metrics.swift`: Xcode 16 checks sources before script phases, and the "Generate Glean metrics" phase declares its output in `$DERIVED_FILE_DIR`. Fixed: `sdk_generator.sh` (glean_parser 3.2.0) is run before xcodebuild with the phase's three YAML inputs, in a venv with `setuptools<81` (glean_parser imports pkg_resources).
- Run 51494195320 (attempt 2): Glean's Metrics.swift is generated; MozillaAppServices' Swift starts compiling. Next stop: `no such module 'SwiftKeychainWrapper'` (FxAClient). Fixed: SwiftKeychainWrapper built at application-services' version (4.0.1, Firefox 36 resolves 3.4.0) like SwiftProtobuf, exported to build/ff36-deps, and put in place of Carthage's in build-ff36.sh. If Firefox 36's own code rejects 4.0.1's API, adapt there.
- Run 51512253677 (attempt 2): **application-services builds** (with SwiftKeychainWrapper). Next stop, in "Build Firefox 36" (Carthage): sentry-cocoa 4.4.3's `SentryCrashMonitor_CPPException.cpp` uses std::terminate_handler / std::set_terminate without `<exception>` (Xcode 16's libc++ no longer brings it in). Fixed: `carthage checkout`, add `#include <exception>`, then `carthage build`; `CARTHAGE_FIXES` in the Carthage cache key (bump it when the source fixes change).
- Run 51530535413: the `<exception>` fix works. Next stop, same library: `SentryCrashMachineContext.c` uses `ucontext64_t`, declared only in `<sys/_types/_ucontext64.h>` by the new SDK. Fixed (include added after the file's own; CARTHAGE_FIXES=2). In sentry-cocoa 4.4.3 no other file uses ucontext64 or std::set_terminate.
- A Firefox 36 run needs the Gecko dist of the current `patches/` (cache key, `fail-on-cache-miss`): push under `tools/firegecko/ff36/` only after the "FireGecko for iOS 12" workflow has built Gecko for those patches.
- The Firefox 36 compile itself (Carthage, then Swift with Xcode 16, then the Gecko port) has **never run yet**. Expect several rounds:
  - Swift 5.3 code under the Swift 6 compiler;
  - iOS 18 SDK conflicts, for example `UIViewController.tab`;
  - places in Firefox 36 that still expect `WKWebView` where `tab.webView` is now a `TabWebView`/`GeckoWebView`;
  - KVO on keys that don't exist.
- To diagnose: download the `ff36-logs` artifact (`xcodebuild.log`, `carthage.log`, `appservices-build.log`), or use `gh run view <id> --log-failed`.

### Making a patch for Firefox 36
Clone `mozilla-mobile/firefox-ios` at `v36.0`, apply `gecko-patches/` (`git apply`), edit, then `git diff > tools/firegecko/ff36/gecko-patches/000N-….patch`. The patches have to apply in order to a clean v36.0.

### Appearance (user's decision, 2026-12-23)
Firefox 36's own look is not wanted ("elle est moche"). Once the compile passes, restyle Firefox 36's UIKit interface to look as close as possible to the FireGecko TrollStore app (1992Ade/firegecko, current Firefox iOS), for **everything that can be done**: address bar and toolbar, tab tray, home / new tab, menus, settings, icons, colours (light/dark). The modern code itself can't run on iOS 12 (iOS 15+, SwiftUI), so this is a reskin done through `gecko-patches/`. Apply at the same time all of FireGecko's own changes from the TrollStore app: remove what is specific to Mozilla/Firefox (accounts, Pocket, sponsored content, Mozilla branding and links, etc., as in firegecko) and use FireGecko's colours. Collect the full list from firegecko first, then make one coherent patch.

### Still to do (TrollStore interface)
- Downloads into Firefox 36's queue (`DownloadQueue`).
- Web apps (Add to Home Screen, full screen, popups). `ios12-app/WebApps.swift` depends on `BrowserTab`, so it needs adapting.
- Welcome tour.
- Reader mode on Gecko.
- Session history restore through `GeckoSessionState`.
- A README for the final IPA and a test list for the user.
- Already in: edge-swipe arrows and pull-to-refresh (centred, rotating) through GeckoWebView/GeckoPullToRefresh; iPhone identity everywhere plus Google exceptions and WebGL (GeckoWebsiteMode, RuntimePreferences); popups and new-window fallback; Telegram; a new tab shows its page at once (didCommit).

---

## Runner shortage
GitHub's macOS runners often lack capacity. The job is then cancelled with "The job was not acquired by Runner of type hosted even after multiple attempts". Fix: `gh run rerun <id> --failed -R 1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync`.

## 2026-12-24 — retours du test de l'IPA A2C31228

Fonctionne : couleurs, tirer pour rafraîchir, PDF, profil dans Caches, sites lourds et vidéos YouTube, WebGL2.

Corrigé dans le patch suivant :
- **Onglets perdus à la fermeture** : enregistrés dans `Caches/com.1992ade.firegecko.legacy/tabs.json` (écrit à chaque changement, sans doublon) en plus des user defaults (`synchronize`). Restaurés d'abord depuis ce fichier.
- **Plantage à la fermeture depuis le sélecteur** (signal 11 après willTerminate) : `_exit(0)` après l'enregistrement et `GeckoRuntime.applicationWillTerminate()`.
- **Appui long sans effet** : `onContextMenu` → feuille d'actions avec les actions de Reynard (lien : nouvel onglet, copier, partager ; image : nouvel onglet, enregistrer dans Photos, copier, copier l'adresse, partager). Pas d'onglet privé. `ContextMenu.swift`.
- **Téléchargements bloqués** (barre qui s'arrête) : `onExternalResponse` n'était pas géré, le corps n'était jamais lu. `Downloads.swift` + `WebResponse+Download.swift` (de Reynard) : confirmation, copie du flux par blocs de 32 Ko en arrière-plan avec progression, fichier dans `/var/mobile/Documents/FireGecko/Downloads`, feuille de partage à la fin.
- **Manque de mémoire** (SIGSEGV après 7 avertissements, 3 onglets dont YouTube) : à chaque avertissement mémoire, les onglets non affichés ferment leur session Gecko et rechargent leur page quand on les affiche (`BrowserTab.unload()`).

Limite connue : la sélection de texte n'existe pas sur iOS 12 (pas de UITextInteraction) ; l'appui long sur du texte simple ne fait donc rien.

### Test du 24/12 après-midi (IPA run 51560314541)
Onglets gardés, appui long et téléchargement fonctionnent. Corrigé ensuite :
- un onglet déchargé pendant son chargement perdait son adresse (`url` encore nil) → `requestedURL` gardé jusqu'au premier changement d'adresse, utilisé pour l'enregistrement, le déchargement et la restauration ;
- faux rapport de plantage après une fermeture propre : la marque « clean exit » est maintenant la dernière ligne avant `_exit(0)` ;
- menu d'appui long sans l'adresse en titre ;
- fin de téléchargement : alerte « Téléchargé » (dossier) avec « Partager… » au lieu d'ouvrir la feuille de partage.

## Firefox 36 — liste FireGecko à appliquer (relevée dans 1992Ade/firegecko, 24/12)

Ordre : 1) IPA assemblée qui se lance ; 2) web apps ; 3) interface.

Retirer (propre à Mozilla / marketing) :
- ligne « Définir comme navigateur par défaut » (et carte du tour de démarrage : iOS 12 n'a pas de navigateur par défaut) ;
- icônes alternatives de l'app (une seule icône FireGecko) ;
- Pocket, contenus sponsorisés, « Ce que Firefox fait de nouveau », liens et marque Mozilla ;
- interrupteurs de télémétrie / rapports de plantage envoyés à Mozilla (rien n'est envoyé).

Remplacer :
- Aide / Signaler un problème / Confidentialité → liens GitHub FireGecko (`FireGeckoLinkSetting`) ;
- Réglages → Confidentialité → « Journal de diagnostic » (`FireGeckoDiagnosticsSetting`, ici le journal du crash catcher) ;
- textes d'installation : AppSync, jamais TrollStore.

Couleurs FireGecko :
- barre de progression en dégradé vert gecko → vert clair → jaune flamme (0.30/0.76/0.23 → 0.61/0.84/0.19 → 1.0/0.82/0.12) ;
- symboles en dégradé (tirer pour rafraîchir, retour) : déjà partagés via `GeckoPullToRefresh` ;
- protections : bouclier vert (actives) / rouge (désactivées), pas le dégradé violet/orange.

Partage :
- « Ajouter à l'écran d'accueil » propre à FireGecko (`AddWebAppActivity`) au lieu de celui d'iOS (qui ouvre Safari) — dépend du portage des web apps.

Apparence moderne (Firefox 36 est en UIKit iOS 12, le code moderne est SwiftUI iOS 15+ : retouche, pas copie) : barre d'adresse et barre d'outils, liste des onglets, page d'accueil, menu, réglages, clair/sombre.
