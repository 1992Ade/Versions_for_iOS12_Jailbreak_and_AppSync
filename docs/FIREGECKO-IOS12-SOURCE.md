# FireGecko for iOS 12 (Jailbreak + AppSync) — source

> **Workflows (2026-12-25):** FireGecko for iOS 12 now has a single workflow, `.github/workflows/ff36.yml` ("FireGecko (iOS 12)"): Swift syntax check on `ff36-wip`; on `main`, the cached iOS 12 Gecko engine (stages through the reusable `build-gecko.yml`) then the app and the `firegecko-ios12` release. `firegecko-ios12.yml`, `ff36-swift-syntax.yml` and `ios12-diagnostics.yml` were removed (the symbolize/audit tools stay in `tools/`). Older mentions below are history.


This repository's main branch also holds the source of **FireGecko's iOS 12 version** (`app/`, `browser/`, `engine/`, `patches/`, `tools/`, next to `TrollBox/` and `ViPER/`): Gecko built
for iOS 12 with Xcode 16, packaged for jailbroken devices with AppSync
Unified. It is a copy of [FireGecko](https://github.com/1992Ade/firegecko)
(the TrollStore version for iOS 15 and later) adapted to iOS 12; see that
repository for how FireGecko works, its features and its credits —
FireGecko is built on Firefox for iOS and on Reynard's Gecko port
([minh-ton/reynard-browser](https://github.com/minh-ton/reynard-browser)).

Installation, the jailbreak tutorial and this version's limitations are in
this repository's [main page](../README.md).

**Status:** version 1.7.3, to be tested. The workflow *FireGecko for iOS 12*
builds Gecko for iOS 12 (only when the engine or its patches change) and
produces `FireGecko-<version>-Jailbreak-AppSync.ipa` as a workflow artifact.

The engine is FireGecko's (TrollStore version 1.7.3): Reynard's Gecko port up
to December 20, 2026, with FireGecko's engine fixes (WebGL 2 through OpenGL ES
3 on older GPUs, no site isolation, data kept apart for web apps). Firefox for
iOS needs iOS 15, so this version has its own light interface in UIKit, with
nothing newer than iOS 12:

- address bar (search with Google), green-to-yellow loading bar, back,
  forward, share, tabs (kept between launches, loaded when shown) and a menu
  (new tab, desktop site, Add to Home Screen, diagnostic journal);
- the same rules as the TrollStore version: FireGecko presents itself as
  Gecko on an iPhone or iPad with the device's iOS version (Google keeps its
  exceptions), new tabs opened by pages load at once, `window.open()` without
  an address works, links to other apps (Telegram, intent://) ask once and
  name the app, pull to refresh with the arrow turning in place, edge swipe
  back and forward;
- **web apps**: Share or menu → Add to Home Screen installs a Home Screen
  icon through a configuration profile; it opens the site full screen in its
  own storage, starting with the browser's cookies for that site. A long press
  with two fingers shows Reload / Back to the browser. Its sign-in windows and
  other pop-ups open full screen, with a Done button;
- page dialogs (alert, confirm, prompt, sign-in, "leave page?") and `<select>`
  lists; color, date and file pickers are not offered yet;
- JIT for content processes through Reynard's ptrace helper when the app runs
  unsandboxed (jailbreak); otherwise pages run without JIT.

Where the iOS 12 changes are:
- `tools/firegecko/ios12-app/`: the app, its Info.plist, entitlements and
  packaging (`build-ios12-app.sh`; the helper extension is declared as a share
  extension, since `com.apple.ar.viewer` only exists from iOS 13);
- `.github/workflows/firegecko-ios12.yml` and the `ios12` variant of
  `build-gecko.yml`;
- `patches/media/libcubeb/src/cubeb_audiounit_ios.mm.patch` (iOS 26 SDK
  symbols mapped for Xcode 16) and `GECKO_IOS_TARGET` in
  `tools/development/build-gecko.sh`.
