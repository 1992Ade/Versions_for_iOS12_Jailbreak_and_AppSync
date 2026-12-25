# ViPER Player for iOS 12

Build folder of [Versions_for_iOS12_Jailbreak_and_AppSync](https://github.com/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync).
It makes **ViPER Player** — VLC for iOS 3.7.4 with the ViPER DSP inside the
app, from [1992Ade/viper-ios](https://github.com/1992Ade/viper-ios) — run on
**iOS 12.2 and later** (jailbreak + AppSync, sideloaded `.ipa`).

**Scope: the player only.** ViPER processes the audio that VLC plays. There
is no system-wide jailbreak tweak, no ViPER4iOS standalone app and no `.deb`
in this version.

## How it is built

| Part | What |
|---|---|
| `ViPER/UPSTREAM` | viper-ios commit the build starts from |
| `ViPER/ios12/App` | iOS 12 replacements of the app's Swift files, copied over upstream's `App/` |
| `ViPER/ios12/Resources/Icons` | Material Design Icons (Apache 2.0) as template images, in place of SF Symbols |
| `ViPER/ios12/scripts/prepare.sh` | Removes the SwiftUI interface and the tweak installer, copies the overlay, sets the deployment target to 12.2 |
| `ViPER/ios12/scripts/typecheck.sh` | Quick Swift type-check for iOS 12.2 before the long VLC build |
| `.github/workflows/viper-ios12.yml` | Type-check, VLC + ViPER build, fake signature (ldid, `ViPER/ios12/entitlements.plist`), IPA checks, `latest` release (through build.yml) |

Upstream's interface uses SwiftUI and Combine (iOS 13+). Here the same
screens are drawn with UIKit through a small declarative layer
(`App/UI/Kit/VKit.swift`: nodes, result builder, in-place update), so the
effect sections, dialogs and texts stay a line-by-line port of the original.
VLC 3.7.4 itself still supports iOS 12.

The `.ipa` is published to the `latest` release (through build.yml) of this repository and
gathered into the main `latest` release.
