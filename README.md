# Versions for iOS 12 (Jailbreak + AppSync)

My apps are built for **TrollStore** (iOS 14+ / 15+). Devices that stop at
iOS 12 — iPhone 5s, 6, 6 Plus, iPad Air, iPad mini 2/3, iPod touch 6 — can't
run TrollStore, but once **jailbroken** with **AppSync Unified** they accept
the apps' own signature and entitlements: the same rights TrollStore gives.
This repository is where those versions live.

**Made for iOS 12 first.** The `.ipa` files here also install on a
jailbroken **iOS 13 or 14** with AppSync, but on those versions the regular
**TrollStore versions** of the apps are the better choice: TrollStore works
without a jailbreak and the App Store has far more apps that are still
compatible. TrollStore installs natively on **iOS 14.0 – 16.6.1, 16.7 RC and
17.0** — not on iOS 13, not on 16.7.x, not on 17.0.1 and later. Since Apple
only lets you update to the **last** iOS of your device, it depends on the
model:

| You are on | Device | What to do |
|---|---|---|
| **iOS 14** | any | Don't update: install TrollStore now and use the TrollStore versions — except **FireGecko**, whose TrollStore version needs iOS 15: on iOS 14, install its version from here with TrollStore ([details](#firegecko)). |
| **iOS 13** | iPhone 6s, 6s Plus, SE (1st generation), 7, 7 Plus, iPod touch (7th generation) | Update: their last iOS is **15**, where TrollStore works. |
| **iPadOS 13** | iPad Air 2, iPad mini 4 | Update: their last iPadOS is **15**, where TrollStore works. |
| **iOS 13** | iPhone 8, 8 Plus, X | ⚠️ Don't update: their last iOS is **16.7.x**, where TrollStore doesn't install without a jailbreak. Stay on iOS 13 and use the versions here. |
| **iPadOS 13** | iPad (5th generation), iPad Pro 9.7-inch, iPad Pro 12.9-inch (1st generation) | ⚠️ Don't update: their last iPadOS is **16.7.x**. Stay on iPadOS 13 and use the versions here. |
| **iPadOS 13** | iPad (6th generation), iPad Pro 10.5-inch, iPad Pro 12.9-inch (2nd generation) | ⚠️ Don't update: their last iPadOS is **17.7.x**. Stay on iPadOS 13 and use the versions here. |
| **iOS 13** | iPhone XR, XS, XS Max, 11 and later | ⚠️ Don't update: their last iOS is 17 or later, where TrollStore doesn't install without a jailbreak. Stay on iOS 13 and use the versions here. |
| **iPadOS 13** | iPad (7th generation), iPad Air (3rd generation), iPad mini (5th generation), iPad Pro 11-inch (1st generation), iPad Pro 12.9-inch (3rd generation) and later | ⚠️ Don't update: their last iPadOS is 18 or later. Stay on iPadOS 13 and use the versions here. |

**In short:** this repository is a **gathered duplicate of my other
repositories**, dedicated only to their **iOS 12 versions for jailbroken
devices with AppSync** (not the regular TrollStore versions). It brings
together, in one place:
- a jailbreak tutorial (Amethyst, or unc0ver) and how to install AppSync Unified;
- how to install the apps, and what to do for the App Store on iOS 12;
- for each app, **what it can't do compared with its main version** — the
  full documentation stays in each app's own repository, linked below;
- a [release](../../releases/latest) that centralises the files: our `.ipa`
  and `.deb`, plus the third-party files we use whenever their licence
  allows it.

## Apps

| | App | What it is | iOS 12 version | Main repository |
|:---:|---|---|---|---|
| <img src="docs/icons/trollbox.png" width="64" alt="TrollBox"> | **TrollBox** | TrollStore utilities toolbox: LocSim, Ad Blocking, Reclaim, App Repack, Badge Color, ResSetter, Supervise… | ✅ Complete, tested — [download](../../releases/latest) · [details](#trollbox) | [1992Ade/TrollBox](https://github.com/1992Ade/TrollBox) |
| <img src="docs/icons/firegecko.png" width="64" alt="FireGecko"> | **FireGecko** | Gecko web browser with the Firefox interface and Home Screen web apps | 🚧 In progress — [details](#firegecko) | [1992Ade/firegecko](https://github.com/1992Ade/firegecko) |
| <img src="docs/icons/viper.png" width="64" alt="ViPER"> | **ViPER Player** | VLC player with ViPER4Android's audio effects built in | ✅ Complete, tested — [download](../../releases/latest) · [details](#viper-player) | [1992Ade/viper-ios](https://github.com/1992Ade/viper-ios) |
| <img src="docs/icons/freegrindretro.png" width="64" alt="Free Grind Retro"> | **Free Grind Retro** | Native, unofficial Grindr client made for iOS 12, with Open Grind's network core | ✅ Works, still improving — [download](../../releases/latest) · [details](#free-grind-retro) | [1992Ade/freegrindretro](https://github.com/1992Ade/freegrindretro) |
| <img src="docs/icons/retrobitchat.png" width="64" alt="RetroBitchat"> | **RetroBitchat** | Bluetooth mesh messaging for when the Internet is cut, compatible with the official bitchat app | ✅ Complete, tested — [download](../../releases/latest) · [details](#retrobitchat) | [1992Ade/RetroBitchat](https://github.com/1992Ade/RetroBitchat) |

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

### Keeping the Amethyst app signed

Amethyst is semi-untethered, so you need its app after **every reboot**. With
a free Apple ID, Plume Impactor's README notes you are limited to **7 days**
and to a limited number of apps you can register. The certificate Plume
creates lasts 365 days, but that is the certificate, not the app's
signature: the app itself stops opening after 7 days (the jailbreak already
installed stays, but you can't re-jailbreak after a reboot).

- **Don't install Amethyst through AppSync/Filza.** After a reboot the device
  isn't jailbroken yet, so AppSync isn't loaded and an AppSync-installed
  Amethyst can't open: you would be stuck until you sideload it again from a
  computer. Amethyst must keep an Apple signature.
- **On the iPhone: ReProvision Reborn.**
  [ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn)
  (soh_satoh, AGPLv3) re-signs apps on the device. It is on the **Havoc**
  repo, already listed in Sileo: search *ReProvision Reborn*
  ([package page](https://havoc.app/package/rpr), id `jp.soh.reprovision`,
  version 0.8.4~release, iOS 9.0–14.8.1, rootful). The `.deb` is also in
  [this repository's release](../../releases/latest) when Havoc answers
  GitHub's servers. Not tested on our side yet: Apple's sign-in service has
  been refusing several on-device signers since autumn 2026.
  The original [ReProvision](https://github.com/Matchstic/ReProvision)
  (Matt Clarke, archived in 2021) isn't offered: its last package (0.5.2)
  made other things crash in our tests, and the two conflict.
- **From the computer:** Plume Impactor can refresh apps it installed,
  automatically on macOS and Windows. On Linux it only tries while the
  iPhone is plugged in, because usbmuxd has no Wi-Fi there. Otherwise,
  reinstall `Amethyst.ipa` with it before the 7 days.
- A paid Apple developer account signs for one year.

### Alternative: unc0ver

[unc0ver](https://unc0ver.dev/) (pwn20wnd and sbingner, last version
**8.0.2**, December 2021,
[releases](https://github.com/pwn20wndstuff/Undecimus/releases)) is also
**semi-untethered**, for iOS 11.0 – 14.3 (A12–A13 up to 14.8). It's the
jailbreak to try if you suspect Amethyst. Our packages are rootful
`iphoneos-arm` .debs, so they install on it too.

1. Install `unc0ver_<version>.ipa` with Plume Impactor (steps 1–4 above),
   open **unc0ver** → *Jailbreak*. Cydia appears on the Home Screen.
2. Keep it signed from the computer (Plume Impactor), as described
   above for Amethyst.

- **One jailbreak per device.** unc0ver installs its own bootstrap (Cydia,
  Substrate), Amethyst installs Procursus (Sileo / Zebra): don't install one
  on top of the other. unc0ver can remove itself (*Settings → Restore
  RootFS*). Amethyst also has a rootfs restore, but in our tests it left
  the installed packages behind; checkra1n's *Restore System* (A11 and
  older, with a computer) did remove them. Restoring the iPhone from a
  computer is **not** a way back: it installs the latest iOS Apple still
  signs, and you lose iOS 12/13.
- Don't install an iOS update: you can't re-jailbreak an iOS version
  unc0ver doesn't support.

## 2. Get the App Store back (StoreAuthFix)

Do this right after the jailbreak, before the Filza steps: the App Store is
needed for **LocalSend** (step 3), which makes sending files to the iPhone
much easier.

Apple retired the sign-in address old iOS versions use, so the App Store
(and iTunes Store) **loses your account** and can't sign in again. In Sileo
(or Zebra / Cydia), add computershik's repo
**`https://computershik73.github.io/repo/`** and install
**[StoreAuthFix](https://computershik73.github.io/repo/apps/ru.computershik.storeauthfix/)**
(iOS 8–13), then respring: it sends the sign-in to Apple's current address
and you can sign in again. (Its `.deb` is also in the
[release](../../releases/latest).)

The App Store then offers, for each app, the **last version compatible with
iOS 12** when the current one needs a newer iOS (for apps already bought or
downloaded once with your Apple ID).

**Optional, but handy:** install **[LocalSend](https://localsend.org/)**
from the App Store on the iPhone, and on the computer (Windows, macOS,
Linux). It sends files over the same Wi-Fi; on the iPhone they land in
LocalSend's folder, easy to open with Filza. Without it, use AirDrop from a
Mac (steps 3 and 4).

## 3. Install Filza and AppSync Unified

In Sileo (or Zebra / Cydia):
1. Install **Filza File Manager** (default repos).
2. Add Karen's repo **`https://cydia.akemi.ai/`** and install
   **AppSync Unified** (akemin-dayo, GPLv3). Prefer this official repo,
   which brings updates.

**If Karen's repo doesn't load** (it is sometimes unreachable), install
AppSync by hand:
1. On the computer, download the AppSync Unified `.deb`
   (`ai.akemi.appsyncunified_<version>_iphoneos-arm.deb`) from
   [the release](../../releases/latest) when it's there, or from Karen's repo
   in a browser.
2. Send it to the iPhone (LocalSend, or AirDrop), open it with **Sileo**
   (*Share* → Sileo) → **Install**, then respring.

## 4. Install our apps

1. Download the app's `.ipa` (and its `.deb`, if any) from the
   [release](../../releases/latest).
2. Send the files to the iPhone:
   - **LocalSend** (if installed in step 2): send from the computer; open
     LocalSend's folder in Filza.
   - **AirDrop** (from a Mac): choose **Filza**; Filza keeps received files
     in `/var/mobile/Documents/Inbox/`.
3. In Filza, tap the `.ipa` → **Install**. A `.deb` installs with
   **Sileo**, not Filza: open it with Sileo (*Share* → Sileo, or from Filza
   *Open in* → Sileo) → **Install**, then respring if asked.

---

## TrollBox

<img src="docs/icons/trollbox.png" width="96" align="right" alt="TrollBox">

Main repository (full documentation of every section):
**[1992Ade/TrollBox](https://github.com/1992Ade/TrollBox)**.

- **Status**: ✅ **complete** — every section tested on an iPhone 5s,
  iOS 12.5.8, jailbroken with Amethyst.
- **File**: `TrollBox-<version>-iOS12-Jailbreak-AppSync.ipa`.
- **After every restart of the iPhone, open TrollBox once.** It starts the
  local Ad Blocking list again (until then, with the local profile, there
  is **no internet**) and applies ResSetter's resolution again. Closing it
  from the app switcher afterwards is fine.
- **iOS**: 12. It also
  installs on a jailbroken iOS 13–14 with AppSync (not tested) — but on
  iOS 14, or if your device can update to iOS 15, prefer the TrollStore
  version (see the table in the introduction).
- **Built from**: the [`TrollBox/`](TrollBox) folder of this repository
  (same code as the TrollStore version, with the iOS 12 changes).

**Limitations compared with the TrollStore version**
- **No Tweaks section.** A jailbroken iOS 12 device already loads tweaks
  through **Cydia Substrate**: install them from your package manager.
  TrollBox's TrollStore injector (TrollFools method, iOS 14+) isn't
  included. On an iPhone 5s some tweaks only start working after a forced
  restart following their installation (seen with Amethyst too): that's
  normal there.
- **Widget in the Today View.** The same widget as the TrollStore version
  (*Close all apps* and *Clean up*), but in the Today View (swipe right on
  the Home Screen → *Edit* → green + next to TrollBox): Home Screen widgets
  are iOS 14+. *Close all apps* (widget or Reclaim) closes every app
  (TrollBox and its local Ad Blocking server excepted), empties the app
  switcher and restarts SpringBoard. No app-switcher button: the kill-all
  tweaks tried on iOS 12 (KillApps crashes everything, KillX is iOS 13+,
  XSwitcher and our own attempt don't show their button) aren't offered.
- **LocSim**: same screen as on iOS 15 (Andromeda's buttons, favourites,
  remembered pin and spoof), rebuilt in UIKit — SwiftUI doesn't exist on
  iOS 12.
- **Ad Blocking**: same as TrollBox v2.4 — three levels, **MYbloXX** (the
  original MYbloXX list, Facebook/Instagram login allowed), **StevenBlack**
  (StevenBlack's list alone, recommended) and **No temptation** (+ fake news,
  gambling, adult, social), read from this repository's release
  (`…/releases/download/latest/<file>`) or served locally **by TrollBox
  itself** (no separate service: it keeps running when TrollBox is closed).
  **After every restart of the iPhone, open TrollBox once**: until then the
  local list isn't served and there is **no internet**. Installing the profile takes effect
  right away (only removing it needs a restart). *Test the list* (Profile
  section) checks that the list is served and blocks.
- **Badge Color**: colour picked with RGB sliders (the system colour picker
  is iOS 14+). The shape (square → circle) is drawn at the badge's real size
  on iOS 12.
- **ResSetter**: as on the TrollStore version, the custom resolution is
  applied again when TrollBox is opened: **after every restart of the
  iPhone, open TrollBox once**.
- **Supervise**: restart the device after the toggle (a respring isn't
  enough) — same as on the TrollStore version.
- **Look**: no dark mode for iOS 12's system controls; icons are
  [Material Design Icons](https://github.com/Templarian/MaterialDesign)
  (SF Symbols don't exist on iOS 12).

## FireGecko

<img src="docs/icons/firegecko.png" width="96" align="right" alt="FireGecko">

Main repository (TrollStore version, iOS 15+, full documentation):
**[1992Ade/firegecko](https://github.com/1992Ade/firegecko)**.
Source of the version here: branch
[`firegecko`](../../tree/firegecko) of this repository.

🚧 **In progress.** A light version is being prepared: Gecko on iOS 12 is
being tested first. If it works, it will be published here as
`FireGecko-Jailbreak-AppSync.ipa`. On these old phones, Home Screen web apps
are the main point of the browser.

Which iOS versions it is for:

| You are on | FireGecko to use |
|---|---|
| iOS 12 – 13 | This version, on a jailbroken device with AppSync Unified. |
| iOS 14 | This version too, installed with **TrollStore** (no jailbreak needed), or with jailbreak + AppSync. FireGecko's TrollStore version is built on Firefox for iOS, which needs iOS 15. |
| iOS 15 and later | The [TrollStore version](https://github.com/1992Ade/firegecko). |

Its limitations compared with the TrollStore version will be listed here
once the first build runs on iOS 12.

## ViPER Player

<img src="docs/icons/viper.png" width="96" align="right" alt="ViPER">

Main repository (iOS 14+, full documentation):
**[1992Ade/viper-ios](https://github.com/1992Ade/viper-ios)**.
Source of the version here: branch [`viper-ios12`](../../tree/viper-ios12)
of this repository.

✅ **Complete, tested.** ViPER Player is VLC for iOS 3.7.4 with the
ViPER DSP inside the app: every effect of ViPER4Android (equalizer,
convolver, ViPER bass and clarity, surround, compressors…) applies to what
VLC plays. File: `ViPER-Player-v<version>-iOS12-Jailbreak-AppSync.ipa`
(iOS 12.2 and later), installed like the other apps (step 4).

What differs from the main version:

- **Player only.** ViPER processes VLC's own audio. There is no system-wide
  jailbreak tweak, no ViPER4iOS app and no `.deb` here; the system-audio
  button of the ViPER tab is gone.
- **Interface rebuilt with UIKit.** The main version draws the ViPER tab
  with SwiftUI, which needs iOS 13. Here the same screens, settings and texts
  are drawn with UIKit; icons are Material Design Icons instead of SF Symbols.
- **Light or dark** follows VLC's own theme (*Settings → Appearance*):
  iOS 12 has no system dark mode.
- Imports (presets, convolver kernels, DDC files) open the Files picker;
  exported debug logs go to VLC's documents (`ViPER-logs`).
- **Settings → Driver version / architecture** describe the ViPER DSP
  engine built into the app (nothing to install): they are information
  only, and tapping the version 7 times turns on debug mode.
- VLC's Siri shortcuts (iOS 14+) are not available on iOS 12.

## Free Grind Retro

<img src="docs/icons/freegrindretro.png" width="96" align="right" alt="Free Grind Retro">

Repository (source, full documentation, builds):
**[1992Ade/freegrindretro](https://github.com/1992Ade/freegrindretro)**.

- **File**: `FreeGrindRetro-<version>.ipa`, in the
  [release](../../releases/latest) of this repository (copied every day) and in
  [its own latest release](https://github.com/1992Ade/freegrindretro/releases/latest), where new versions come first.
- **iOS**: 12 and later. On iOS 12–13, install it like the other apps
  (step 4); on iOS 14 and later, the same file installs with TrollStore
  (versions listed in the introduction) or by sideloading.
- **One version only**: unlike the other apps, it has no separate
  TrollStore version. Its interface is native UIKit; Open Grind and Free
  Grind need a newer WebKit than iOS 12's.
- **Signing in on iOS 12**: email and Google work. Facebook and Apple don't:
  sign in on a more recent iPhone, then scan its **QR code**
  ([how](https://github.com/1992Ade/freegrindretro#signing-in-what-works-december-2026)).
- Unofficial, not affiliated with Grindr.

## RetroBitchat

<img src="docs/icons/retrobitchat.png" width="96" align="right" alt="RetroBitchat">

Repository (source, full documentation, builds):
**[1992Ade/RetroBitchat](https://github.com/1992Ade/RetroBitchat)**.

- **File**: `RetroBitchat-<version>.ipa`, in the
  [release](../../releases/latest) of this repository (copied every day) and in
  [its own latest release](https://github.com/1992Ade/RetroBitchat/releases/latest), where new versions come first.
- **iOS**: 12.2 and later (iPhone 5s and up). On iOS 12–13, install it like
  the other apps (step 4); on iOS 14 and later, the same file installs with
  TrollStore or by sideloading.
- **One version only**, made for Internet shutdowns: **Bluetooth mesh only**.
  Text, photos and voice notes pass both ways with the official bitchat app
  (tested against bitchat 2.2.2 from the App Store, on iOS 12.5.8 and 15.8).
- **Not included**, compared with the official app: Tor, Wi-Fi Aware, UWB,
  LoRa, Cashu, groups and the board (their packets are still relayed for
  others). An experimental Nostr mode exists but is off by default.
- An old iPhone left plugged in can serve as a **relay** only (energy mode in
  Settings).
- Unofficial, not affiliated with the bitchat project.

---

## Files in the release

The [release](../../releases/latest) is rebuilt by GitHub Actions (on every
push, every day, or by hand): the apps are built from their folders here, and the
third-party files are fetched, so that everything is in one place:

| File | From | Licence |
|---|---|---|
| `TrollBox-<version>-iOS12-Jailbreak-AppSync.ipa` | [`TrollBox/`](TrollBox) (built here) | ours |
| `MYbloXXOriginal.pac`, `MYbloXXStevenBlack.pac`, `MYbloXXNoTemptation.pac`, `TrollBoxAdBlock-*-github.mobileconfig` | [`TrollBox/`](TrollBox) (built here) — Ad Blocking's GitHub source for the iOS 12 app | ours (StevenBlack hosts, MIT) |
| `FireGecko-Jailbreak-AppSync.ipa` (once published) | branch [`firegecko`](../../tree/firegecko) (built here) | ours |
| `ViPER-Player-v<version>-iOS12-Jailbreak-AppSync.ipa` | branch [`viper-ios12`](../../tree/viper-ios12) (built here, from [1992Ade/viper-ios](https://github.com/1992Ade/viper-ios)) | GPL-3.0; ViPERDSP non-commercial; VLC MPL-2.0 / GPL-2.0+ |
| `FreeGrindRetro-<version>.ipa` | [1992Ade/freegrindretro](https://github.com/1992Ade/freegrindretro/releases/latest) (built there, copied unchanged) | MIT; Agora video SDK under its own terms |
| `RetroBitchat-<version>.ipa` | [1992Ade/RetroBitchat](https://github.com/1992Ade/RetroBitchat/releases/latest) (built there, copied unchanged) | Unlicense (public domain); Monocypher CC0 / BSD-2, libsecp256k1 MIT |
| `Amethyst.ipa` | [staturnzz/amethyst](https://github.com/staturnzz/amethyst/releases) | MIT |
| `ai.akemi.appsyncunified_<version>_iphoneos-arm.deb` (when Karen's repo answers GitHub's servers) | [Karen's repo](https://cydia.akemi.ai/) · [source](https://github.com/akemin-dayo/AppSync) | GPLv3 |
| `jp.soh.reprovision_<version>_iphoneos-arm.deb` (when Havoc answers GitHub's servers) | [Havoc](https://havoc.app/package/rpr) · [source](https://github.com/sohsatoh/ReProvision-Reborn) | AGPLv3, copied unchanged |
| `ru.computershik.storeauthfix_<version>_iphoneos-arm.deb` | [computershik's repo](https://computershik73.github.io/repo/) | free tweak, copied unchanged with credit |

Install from their repos when you can: they bring updates. Linked only: **Filza**,
**Choicy** (no packaged build on GitHub), **Plume Impactor** (desktop app).

## Credits

[Amethyst](https://github.com/staturnzz/amethyst) (staturnzz) ·
[unc0ver](https://unc0ver.dev/) (pwn20wnd, sbingner) ·
[Plume Impactor](https://github.com/khcrysalis/PlumeImpactor) (khcrysalis) ·
[AppSync Unified](https://github.com/akemin-dayo/AppSync) (akemin-dayo) ·

[StoreAuthFix](https://computershik73.github.io/repo/apps/ru.computershik.storeauthfix/) (computershik) ·
[ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn) (soh_satoh) ·
[Choicy](https://github.com/opa334/Choicy) (opa334) ·
Filza (TIGI Software).
Each app's own credits are in its main repository.
