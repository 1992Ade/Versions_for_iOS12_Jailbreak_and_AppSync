# Versions for iOS 12–13 (Jailbreak + AppSync)

My apps are built for **TrollStore** (iOS 14+ / 15+). Devices that stop at
iOS 12 — iPhone 5s, 6, 6 Plus, iPad Air, iPad mini 2/3, iPod touch 6 — can't
run TrollStore, but once **jailbroken** with **AppSync Unified** they accept
the apps' own signature and entitlements: the same rights TrollStore gives.
This repository is where those versions live.

**In short:** this repository is a **gathered duplicate of my other
repositories**, dedicated only to their **iOS 12–13 versions for jailbroken
devices with AppSync** (not the regular TrollStore versions). It brings
together, in one place:
- a jailbreak tutorial (Amethyst) and how to install AppSync Unified;
- how to install the apps, and what to do for the App Store on iOS 12;
- for each app, **what it can't do compared with its main version** — the
  full documentation stays in each app's own repository, linked below;
- a [release](../../releases/latest) that centralises the files: our `.ipa`
  and `.deb`, plus the third-party files we use whenever their licence
  allows it.

## Apps

| | App | What it is | iOS 12–13 version | Main repository |
|:---:|---|---|---|---|
| <img src="docs/icons/trollbox.png" width="64" alt="TrollBox"> | **TrollBox** | TrollStore utilities toolbox: LocSim, Ad Blocking, Reclaim, App Repack, Badge Color, ResSetter, Supervise… | ✅ Test build — [download](../../releases/latest) · [details](#trollbox) | [1992Ade/TrollBox](https://github.com/1992Ade/TrollBox) |
| <img src="docs/icons/firegecko.png" width="64" alt="FireGecko"> | **FireGecko** | Gecko web browser with the Firefox interface and Home Screen web apps | 🚧 In progress — [details](#firegecko) | [1992Ade/firegecko](https://github.com/1992Ade/firegecko) |

## 1. Jailbreak with Amethyst

[Amethyst](https://github.com/staturnzz/amethyst) (staturnzz, MIT) is a
**semi-untethered** jailbreak for every device on **iOS 12.0 – 13.7**: after
each reboot, open the Amethyst app and jailbreak again.

1. On your computer (macOS, Windows or Linux), install
   **[Plume Impactor](https://github.com/khcrysalis/PlumeImpactor/releases)**.
2. Download `Amethyst.ipa` (from
   [its releases](https://github.com/staturnzz/amethyst/releases), or from
   [this repository's release](../../releases/latest)).
3. Plug the iPhone in, open Plume Impactor, sign in with your Apple ID and
   install `Amethyst.ipa`.
4. On the iPhone: *Settings → General → Device Management* → trust your
   Apple ID.
5. Open **Amethyst** → *Jailbreak*. After the respring, the package manager
   (Sileo / Zebra) is on the Home Screen.

> With a free Apple ID, the Amethyst app expires after 7 days: reinstall it
> with Plume Impactor when needed (the jailbreak itself stays installed).

## 2. Install AppSync Unified and Filza

In Sileo (or Zebra / Cydia):
1. Add Karen's repo **`https://cydia.akemi.ai/`** and install
   **AppSync Unified** (akemin-dayo, GPLv3). Prefer this official repo:
   its author warns against unofficial copies.
2. Install **Filza File Manager** (default repos).

## 3. Install our apps

1. Download the app's `.ipa` (and its `.deb`, if any) from the
   [release](../../releases/latest).
2. Send the files to the iPhone with **AirDrop** and choose **Filza**:
   Filza keeps received files in `/var/mobile/Documents/Inbox/`.
3. In Filza, open `/var/mobile/Documents/Inbox/`, tap the `.ipa` →
   **Install**. For a `.deb`: tap it → **Install**.

## 4. App Store on iOS 12

Apple retired the sign-in address old iOS versions use, so the App Store
(and iTunes Store) **loses your account** and can't sign in again. Install
the jailbreak tweak
**[StoreAuthFix](https://computershik73.github.io/repo/apps/ru.computershik.storeauthfix/)**
(computershik, iOS 8–13, repo `https://computershik73.github.io/repo/`): it
sends the sign-in to Apple's current address, and you can sign in again.

---

## TrollBox

<img src="docs/icons/trollbox.png" width="96" align="right" alt="TrollBox">

Main repository (full documentation of every section):
**[1992Ade/TrollBox](https://github.com/1992Ade/TrollBox)**.

- **File**: `TrollBox-<version>-iOS12-Jailbreak-AppSync.ipa`.
- **iOS**: 12 (tested on iPhone 5s, iOS 12.5.8, Amethyst). iOS 13 is not
  tested.
- **Built from**: branch [`ios12`](https://github.com/1992Ade/TrollBox/tree/ios12)
  of the main repository.

**Limitations compared with the TrollStore version**
- **Tweaks — on iOS 12 we switch to Substrate.** A jailbroken iOS 12 device
  already loads tweaks through **Cydia Substrate** (or the injector your
  jailbreak ships: Substitute, libhooker). TrollBox's TrollStore injector
  (TrollFools method, whose tools need iOS 14+) is not included; the section
  is a guide:
  - install tweaks from your package manager;
  - to load a loose `.dylib`, copy it with its `.plist` filter into
    `/Library/MobileSubstrate/DynamicLibraries`, then respring;
  - to choose which apps get which tweaks: **Choicy** (opa334) — or
    **libhooker-configurator** if your jailbreak uses libhooker.
- **Kill All**: no Home Screen widget (iOS 14+) and no *Close all apps*
  button. On a jailbroken iOS 12, install **XSwitcher** (CUNSTUCK, free,
  BigBoss repo, iOS 11–12): swipe down on a card in the app switcher →
  *Kill All*. (CloseAll, used on iOS 15, doesn't work on iOS 12.)
- **LocSim**: same screen as on iOS 15 (Andromeda's buttons, favourites,
  remembered pin and spoof), rebuilt in UIKit — SwiftUI doesn't exist on
  iOS 12.
- **Ad Blocking — local list**: needs the rootful service package
  `trollbox-pacd_<version>_iphoneos-arm.deb` (in the
  [release](../../releases/latest), or installable from the app).
- **Badge Color**: colour picked with RGB sliders (the system colour picker
  is iOS 14+).
- **Supervise**: restart the device after the toggle (a respring isn't
  enough) — same as on the TrollStore version.
- **Look**: no dark mode for iOS 12's system controls; icons are
  [Material Design Icons](https://github.com/Templarian/MaterialDesign)
  (SF Symbols don't exist on iOS 12).

## FireGecko

<img src="docs/icons/firegecko.png" width="96" align="right" alt="FireGecko">

Main repository: **[1992Ade/firegecko](https://github.com/1992Ade/firegecko)**.

🚧 **In progress.** A light version for jailbroken iOS 12 is being prepared:
Gecko on iOS 12 is being tested first. If it works, it will be published here
as `FireGecko-Jailbreak-AppSync.ipa`, with its limitations compared with the
TrollStore version (iOS 15+). On these old phones, Home Screen web apps are
the main point of the browser.

---

## Files in the release

The [release](../../releases/latest) is rebuilt by GitHub Actions
(on every push, every day, or by hand) so that everything is in one place:

| File | From | Licence |
|---|---|---|
| `TrollBox-<version>-iOS12-Jailbreak-AppSync.ipa` | [TrollBox `ios12`](https://github.com/1992Ade/TrollBox/releases/tag/ios12-test) | ours |
| `trollbox-pacd_<version>_iphoneos-arm.deb` | [TrollBox `ios12`](https://github.com/1992Ade/TrollBox/releases/tag/ios12-test) | ours |
| `Amethyst.ipa` | [staturnzz/amethyst](https://github.com/staturnzz/amethyst/releases) | MIT |

Linked only — no licence allowing redistribution, or their authors ask to
use the official source: **AppSync Unified** (`https://cydia.akemi.ai/`),
**StoreAuthFix** (`https://computershik73.github.io/repo/`), **XSwitcher**
(BigBoss), **Filza**, **Plume Impactor** (desktop app). **Choicy** (MIT) is
linked too: it has no packaged build on GitHub, install it from your package
manager.

## Credits

[Amethyst](https://github.com/staturnzz/amethyst) (staturnzz) ·
[Plume Impactor](https://github.com/khcrysalis/PlumeImpactor) (khcrysalis) ·
[AppSync Unified](https://github.com/akemin-dayo/AppSync) (akemin-dayo) ·
[StoreAuthFix](https://computershik73.github.io/repo/apps/ru.computershik.storeauthfix/) (computershik) ·
[Choicy](https://github.com/opa334/Choicy) (opa334) ·
XSwitcher (CUNSTUCK) · Filza (TIGI Software).
Each app's own credits are in its main repository.
