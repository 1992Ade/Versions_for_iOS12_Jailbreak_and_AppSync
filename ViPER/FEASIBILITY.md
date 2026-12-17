# ViPER Player / ViPER4iOS on iOS 12 (jailbreak + AppSync) — feasibility

Study of [1992Ade/viper-ios](https://github.com/1992Ade/viper-ios) at `v1.2`
(VLC for iOS submodule `45fe7aa`, VLC 3.7.4 / MobileVLCKit 3.7.4 / libvlc
3.0.24; ViPERDSP `f515736`). Target: iOS 12.2 – 12.5.x first (iPhone 5s, 6,
6 Plus, iPad Air, iPad mini 2/3, iPod touch 6), jailbroken with Amethyst
(rootful) + AppSync Unified. Same build should also run on a rootful
iOS 13–14.

**Verdict: feasible, no older VLC needed.** The player base already supports
iOS 12; what has to be back-ported is ViPER's own layer, and almost all of
that work is the interface (SwiftUI → UIKit). The DSP, the audio tap and the
tweak logic carry over.

## 1. Part by part

| Part | Today (main repo) | On iOS 12 | Work |
|---|---|---|---|
| **VLC for iOS 3.7.4** (player, media library) | Built as-is, deployment target raised to 14.0 by `scripts/integrate.rb` | VLC's own project already targets **iOS 12** (`Podfile`: `platform :ios, '12.0'`; `VLC-iOS-Screenshots` 12.2); its iOS 13+ code is behind `#available` checks, no SwiftUI. MobileVLCKit 3.7.4 installs with that platform. | **None** — keep 3.7.4, just don't raise the target. An older VLC would only lose libvlc fixes. |
| **ViPERDSP** (C/C++17) + `Engine/ViperBridge.cpp` | Plain C++17, no `std::filesystem`, `<shared_mutex>`, `to_chars`… | All of it is available on iOS 12 | None |
| **In-app tap** (`Engine/ViperAudioTap.m`, `ViperBootstrap.m`, fishhook) | Rebinds `AudioUnitSetProperty`, wraps VLC's RemoteIO render callback | Same AudioToolbox APIs; MobileVLCKit 3.x uses the same RemoteIO output on iOS 12 | None (to confirm on the device) |
| **Model / logic** (`App/Data`, `App/Effect`, `App/Viper`, `App/Service`, `App/Audio`, `App/Utils`) | Foundation/AVFoundation, plus **Combine** (`@Published`, `sink`, `assign`) in `ViperRepository`, `AudioOutputDetector`, `ViperService`, `MainViewModel` | Combine is iOS 13+ | Small: replace the ~10 Combine subscriptions with closures/`NotificationCenter` (same data flow). `TweakInstaller` uses `connectedScenes` (iOS 13) → key window. |
| **ViPER interface** (`App/UI/**`, 3 916 lines + `ViperTab.swift` 185 + `MainViewModel` binding) | **SwiftUI** throughout: 75 sliders, sections, dialogs, presets/devices/status, debug log, EQ graph, `fileImporter`, `LazyVStack`, `ScrollViewReader`, `UIHostingController` | **SwiftUI doesn't exist on iOS 12** | **Main cost: rewrite in UIKit**, same screens and every option (as was done for TrollBox's LocSim). SF Symbols (iOS 13) → bundled icons (Material Design Icons, as TrollBox iOS 12): `arrow.left`, `arrowtriangle.down.fill`, `checkmark`, `chevron.right`, `magnifyingglass`, `pencil`, `plus`, `power`, `xmark`. `fileImporter` → `UIDocumentPickerViewController(documentTypes:in:)`. `UIAction` buttons (iOS 14) in the top bar → target/action. |
| **VLC patches** (`scripts/integrate.rb`: tabs, top bars, colours, About, no donations) | Text substitutions in VLC sources | They still apply; the nav-bar ones sit inside VLC's `@available(iOS 13.0)` block, so on iOS 12 the bar keeps VLC's default hairline/title font (cosmetic only) | Set `DEPLOYMENT_TARGET = '12.2'` for this build |
| **System-wide tweak** (`jailbreak/Tweak.mm`, 607 lines) | Theos roothide/rootless, `iphone:clang:latest:15.0`, arm64+arm64e, installed in `/usr/lib/TweakInject`, `Depends: firmware (>= 15.0), ellekit \| mobilesubstrate` | Rootful: no jbroot prefix (`JBPath` must return the plain path), Substrate-style loader | Small for the build: rootful scheme, `TARGET := iphone:clang:latest:12.2`, `ARCHS = arm64 arm64e` with the arm64e slice in the **old (iOS 12–13) ABI** (§3), install path `/Library/MobileSubstrate/DynamicLibraries`, `Architecture: iphoneos-arm`, `Depends: firmware (>= 12.2), mobilesubstrate`. **Behaviour must be validated on the device** (§3). |
| **ViPER4iOS** (standalone manager) | Same `App/` sources, SwiftUI `@main`, target 15.0, roothide/rootless `.deb` | Rootful: app in `/Applications`; `ViperPlatform.jbroot` already returns `""` when the app sits in `/Applications` | Comes with the UIKit UI: a `UIApplicationDelegate` entry point instead of `@main App`. |
| **Build / CI** | `macos-15`, Xcode 16.4 | Xcode 16 still accepts iOS 12.0+ deployment targets for arm64 | A job in this repository's workflow: build the `.ipa` with target 12.2, the rootful tweak `.deb`, and the rootful ViPER4iOS `.deb`, like TrollBox here. The tweak's arm64e slice needs an old-ABI toolchain next to Xcode 16 (§3). |

Swift runtime: iOS 12.2 and later ship the Swift runtime in the OS, so the
target is **12.2** (every device that stops at iOS 12 can update to 12.5.x).
12.0–12.1 are not worth supporting.

## 2. Proposed shape for this repository

Same model as TrollBox here: the iOS 12 code lives in this repository and
follows the main repo.

- `ViPER/` — iOS 12 copies of the parts that differ: `App/UI` (UIKit), the
  Combine-free model files, `ViperTab.swift`, the rootful tweak `Makefile` /
  `control`, the standalone entry point, and an `integrate.rb` with target
  12.2. Everything unchanged (ViPERDSP, `Engine/`, `Shared/`, `Tweak.mm`
  logic, strings, icons, branding) is taken from `1992Ade/viper-ios` at build
  time (submodule or checkout in CI), not duplicated.
- Release files: `ViPER-Player-v<version>-iOS12-Jailbreak-AppSync.ipa`,
  `ViPER-Player-System-v<version>_iphoneos-arm.deb` (also bundled in the
  `.ipa` for the system-audio button, with a third *rootful* choice) and
  `ViPER4iOS-v<version>_iphoneos-arm.deb`.

Order of work:
1. **Probe build of the tweak** (rootful, arm64 + old-ABI arm64e, current UI untouched):
   install on the iPhone 5s and read the audio report / input-peak test.
   This decides whether system-wide ViPER works on iOS 12 before the big
   UI rewrite.
2. Model layer without Combine; `integrate.rb` at 12.2; check that VLC 3.7.4
   + the in-app tap run on the 5s with a temporary minimal ViPER screen.
3. UIKit rewrite of the ViPER screen, section by section, identical to the
   main version (all options, same ranges, same ⓘ texts).
4. ViPER4iOS rootful package, CI job, README section here.

## 3. What only the device can tell (risks)

- **Where the mix goes through in `mediaserverd` on iOS 12.** The tweak
  hooks `AudioUnitRender` and picks the mixer / output units; the audio
  graph of iOS 12's `mediaserverd` may differ from iOS 15. The tweak's audio
  report (Auto/mixer, output unit, both, observe only) exists precisely for
  this, so step 1 answers it. If `AudioUnitRender` isn't on the path, other
  hook points would have to be found — the one real unknown of the port.
- **Settings folder readable by `mediaserverd`.** On rootful the link folder
  becomes the real `/var/mobile/Library/ViPERPlayer`. Whether iOS 12's
  `mediaserverd` sandbox, as patched by Amethyst, lets it read there must be
  checked; fallback: a folder under `/Library/` (tweak space), still written
  by the SpringBoard relay.
- **CPU on A7/A8.** The full chain (31-band FIR EQ, convolver with a long
  kernel, Headphone surround+ quality 4) running in real time in
  `mediaserverd` on an iPhone 5s may be heavy; to be measured. Worst case:
  document which effects to avoid on these devices, without removing any.
- **arm64e on iOS 12–13 (A12 and later) — variant built, not testable
  here.** On these devices `mediaserverd` and SpringBoard run as arm64e and
  only load arm64e libraries, and since Xcode 12 the arm64e ABI is the
  iOS 14 one, which iOS 12–13 refuse. The tweak therefore ships, in the same
  `.deb` / dylib, an arm64 slice (A7–A11) **and an arm64e slice built in the
  old ABI** (Xcode 11.7-era toolchain), plus an **arm64e slice in the new
  ABI** for iOS 14 (§3b). dyld picks the slice that matches the running iOS;
  standard `lipo` refuses two arm64e slices, so they are joined with a
  patched lipo / fat-Mach-O script, as Theos' dual-ABI work and Frida do.
  - Build: Xcode 11 does not install on the `macos-15` runners, so the old
    toolchain is used from Theos without the Xcode app: either an Xcode 11.7
    `XcodeDefault.xctoolchain` selected with Theos' `PREFIX` variable, or a
    Linux job with an old-ABI iOS clang toolchain. Which one works with
    `substrate.h` and the C++17 ViPERDSP sources is settled when the job is
    written; the arm64e slice is then checked with an old/new-ABI checker
    (e.g. NightwindDev/oldabichecker) before release.
  - **Testing: the author has no A12+ device on iOS 12–13.** The release and
    the README section will say so plainly and ask owners of an iPhone XR,
    XS, XS Max, 11 (or a recent iPad) still on iOS 12–13 to try the tweak and
    report back (audio report + input-peak test), until it is confirmed.

## 3b. iOS 14: same rootful tweak, not the 15+ one

Every jailbreak for iOS 14 is **rootful** (checkra1n, unc0ver, Taurine,
Fugu14-based). The rootless / roothide jailbreaks (Dopamine, palera1n
rootless) start at iOS 15. So the main repository's tweak packages
(`iphoneos-arm64`, `/var/jb`, `firmware >= 15.0`) **cannot** install on a
jailbroken iOS 14: falling back to the 15+ version is not an option for the
tweak. The rootful tweak built here covers iOS 14 instead.

Decision: **everything jailbreak-related for iOS 12–14 lives in this 12+
version**; the main repository stays iOS 15+ for its tweaks and is not
changed.

| iOS 14 setup | What to use |
|---|---|
| TrollStore or sideload, no jailbreak | main ViPER Player `.ipa` (iOS 14+), from the main repository |
| Jailbroken (checkra1n on A7–A11 up to 14.8.1; unc0ver / Taurine / Fugu14 on A12–A14 up to 14.5.1) | **this repository's** ViPER Player 12+ `.ipa` (its system-audio button offers the rootful tweak) or ViPER4iOS rootful, plus the rootful tweak — arm64 slice on A7–A11, new-ABI arm64e slice on A12–A14 |

So the tweak dylib carries three slices: `arm64`, `arm64e` old ABI
(iOS 12–13) and `arm64e` new ABI (iOS 14). `Depends: firmware (>= 12.2)`
and no upper bound below 15.

The 12+ ViPER Player bundles only the rootful tweak and its system-audio
dialog offers only that one. The main ViPER Player is not modified: its
README can simply point jailbroken iOS 14 users here, as for iOS 12.

How it is checked without the devices:
- In CI: `lipo -detailed_info` must list the three slices, the
  old/new-ABI checker must report the expected ABI for each arm64e slice,
  and `vtool` must show minimum OS 12.2.
- On the iPhone 5s (iOS 12, arm64): the arm64 slice, the full behaviour.
- **Untested until someone reports:** iOS 13 (any device), iOS 14 (any
  device), and every arm64e slice. The README section and the release notes
  list these combinations as untested and ask for reports (audio report +
  input-peak test).

## 4. Limitations to expect in the iOS 12 version (vs main)

- Interface rebuilt in UIKit: same screens and options, small visual
  differences (no SF Symbols, no iOS 13 nav-bar styling, no dark system
  controls).
- System-wide tweak: rootful only, for iOS 12.2–14.x. Tested on iOS 12
  (arm64) only; iOS 13, iOS 14 and both arm64e slices are included but
  **untested** until someone with such a device confirms them.
- ViPER4iOS: rootful `.deb` only.
- Everything else (DSP, all effects, presets, per-device settings, `.vdc` /
  kernel / preset import, Pre-amp, languages) unchanged.
