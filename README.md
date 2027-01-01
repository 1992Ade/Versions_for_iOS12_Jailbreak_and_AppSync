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

| | App | What it is | Minimum iOS | iOS 12 version | Main repository |
|:---:|---|---|:---:|---|---|
| <img src="docs/icons/trollbox.png" width="64" alt="TrollBox"> | **TrollBox** | TrollStore utilities toolbox: LocSim, Ad Blocking, Reclaim, App Repack, Badge Color, ResSetter, Supervise… | **12.0** | ✅ Complete, tested — [download](../../releases/latest) · [details](#trollbox) | [1992Ade/TrollBox](https://github.com/1992Ade/TrollBox) |
| <img src="docs/icons/firegecko.png" width="64" alt="FireGecko"> | **FireGecko** | Gecko web browser with the Firefox interface and Home Screen web apps | **12.2** | ✅ Works, tested — [download](../../releases/latest) · [details](#firegecko) | [1992Ade/firegecko](https://github.com/1992Ade/firegecko) |
| <img src="docs/icons/viper.png" width="64" alt="ViPER"> | **ViPER Player** | VLC player with ViPER4Android's audio effects built in | **12.2** | ✅ Complete, tested — [download](../../releases/latest) · [details](#viper-player) | [1992Ade/viper-ios](https://github.com/1992Ade/viper-ios) |
| <img src="docs/icons/freegrindretro.png" width="64" alt="Free Grind Retro"> | **Free Grind Retro** | Native, unofficial Grindr client made for iOS 12, with Open Grind's network core | **12.0** | ✅ Works, still improving — [download](../../releases/latest) · [details](#free-grind-retro) | [1992Ade/freegrindretro](https://github.com/1992Ade/freegrindretro) |
| <img src="docs/icons/retrobitchat.png" width="64" alt="RetroBitchat"> | **RetroBitchat** | Bluetooth mesh messaging for when the Internet is cut, compatible with the official bitchat app | **12.2** | ✅ Complete, tested — [download](../../releases/latest) · [details](#retrobitchat) | [1992Ade/RetroBitchat](https://github.com/1992Ade/RetroBitchat) |
| <img src="docs/icons/reprovision.png" width="64" alt="ReProvision Omnisette"> | **ReProvision Omnisette** | Re-signs sideloaded apps on the device (fork of ReProvision Reborn) | **12.0** | ✅ Works, tested — [download](../../releases/latest) · [details](#reprovision-omnisette) | here, branch [`reprovision`](../../tree/reprovision/ReProvision) |

## 1. Jailbreak with Amethyst

[Amethyst](https://github.com/staturnzz/amethyst) (staturnzz, MIT) is a
**semi-untethered** jailbreak for every device on **iOS 12.0 – 13.7**: after
each reboot, open the Amethyst app and jailbreak again.

1. On your computer, install one of these:
   - **[AltServer](https://altstore.io)** (AltStore's computer app), on Windows or
     macOS: **1.8.8 or later**, older ones can no longer sign in;
   - **[iloader](https://iloader.app)** (from the SideStore community), on Windows,
     macOS or Linux: take the latest version.
2. Download `Amethyst.ipa` (from
   [its releases](https://github.com/staturnzz/amethyst/releases), or from
   [this repository's release](../../releases/latest)).
3. Plug the iPhone in and install `Amethyst.ipa` with your Apple ID:
   - **AltServer:** hold **Shift** (Windows) or **Option** (macOS), click its icon
     near the clock, then *Sideload .ipa…*;
   - **iloader:** sign in, then *Import IPA*.
4. On the iPhone: *Settings → General → Device Management* → trust your
   Apple ID.
5. Open **Amethyst** → *Jailbreak*. After the respring, the package manager
   (Sileo / Zebra) is on the Home Screen.

> [!NOTE]
> Only these **computer** apps are needed. The **AltStore** and **SideStore** apps
> themselves don't install on iOS 12: they now need iOS 17.4 and iOS 15. We haven't
> tested these two computer apps with an iOS 12 device yet: tell us in an
> [issue](../../issues) if one fails.
>
> This guide used to recommend **Plume Impactor**: its repository is archived and
> its sign-in no longer works.

### Keeping the Amethyst app signed

Amethyst is semi-untethered, so you need its app after **every reboot**. With
a free Apple ID, an app stops opening after **7 days**, and you can have 3 of
them at a time. The jailbreak already running stays, but you can't jailbreak
again after a reboot.

- **Don't install Amethyst through AppSync/Filza.** After a reboot the device
  isn't jailbroken yet, so AppSync isn't loaded and an AppSync-installed
  Amethyst can't open: you would be stuck until you sideload it again from a
  computer. Amethyst must keep an Apple signature.
- **From the iPhone: [ReProvision Omnisette](#reprovision-omnisette)**, our fork of
  ReProvision Reborn. It signs in with a free Apple ID (preferably a secondary one), then signs
  and installs `Amethyst.ipa` on the device: open the file with ReProvision (from
  Filza, for example) and tap **INSTALL**. Tested on an iPhone 5s with iOS 12.5.8
  (January 2027). Amethyst weighs 116 MB: keep the screen on. Sign it again before
  the 7 days; the app can do it by itself, which we haven't tested yet. Keep a way
  to do it from a computer: Apple changes its sign-in often, and ReProvision can
  stop working.
  [ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn) itself
  (soh_satoh, on the [Havoc](https://havoc.app/package/rpr) repo) can't sign in for
  now. The original [ReProvision](https://github.com/Matchstic/ReProvision)
  (Matt Clarke, archived in 2021) isn't offered: its last package (0.5.2)
  made other things crash in our tests, and it conflicts with the others.
- **From the computer:** install `Amethyst.ipa` again with AltServer or iloader
  before the 7 days, as in step 3. It doesn't renew itself: the AltStore app that
  does this needs a more recent iOS.
- A paid Apple developer account signs for one year.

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
   [the release](../../releases/latest). It is taken from Karen's repo when it
   answers, otherwise from the newest
   [AppSync Unified GitHub release](https://github.com/akemin-dayo/AppSync/releases).
2. Send it to the iPhone (LocalSend, or AirDrop), open it with **Sileo** or
   **Zebra** (*Share* → Sileo / Zebra) → **Install**, then respring.

**Which AppSync `.deb`?** The one in our release is the **rootful**
(`iphoneos-arm`) build, for the jailbreaks of iOS 12 – 14 (Amethyst, unc0ver,
checkra1n, Taurine, Odyssey…). A **rootless** jailbreak (iOS 15 and later:
Dopamine, palera1n rootless) needs the `iphoneos-arm64` build instead:
download it from the
[AppSync Unified GitHub releases](https://github.com/akemin-dayo/AppSync/releases),
or install AppSync from Karen's repo in your package manager, which picks the
right one for your jailbreak.

## 4. Install our apps

1. Download the app's `.ipa` (and its `.deb`, if any) from the
   [release](../../releases/latest).
2. Send the files to the iPhone:
   - **LocalSend** (if installed in step 2): send from the computer; open
     LocalSend's folder in Filza.
   - **AirDrop** (from a Mac): choose **Filza**; Filza keeps received files
     in `/var/mobile/Documents/Inbox/`.
3. In Filza, tap the `.ipa` → **Install**. A `.deb` installs with
   **Sileo** or **Zebra**, not Filza: open it with one of them (*Share* →
   Sileo / Zebra, or from Filza *Open in*) → **Install**, then respring if
   asked.

## Jailbreak tweaks in this repository

Tweaks are packages (`.deb`) that change iOS or other apps through Cydia
Substrate; they need the jailbreak and install with Sileo (or Zebra /
Cydia). These are the ones this guide recommends, and what each brings to
an iOS 12 device. Their `.deb` is in our [release](../../releases/latest)
when we can copy it; otherwise, add their repo in your package manager:

| Tweak | What it is for | Where to get it |
|---|---|---|
| **AppSync Unified** (akemin-dayo) | Lets iOS install `.ipa` files that aren't signed by Apple, with their own entitlements: without it, none of our apps install. | [Karen's repo](https://cydia.akemi.ai/) · copy in the [release](../../releases/latest) |
| **StoreAuthFix** (computershik) | Brings the App Store sign-in back on iOS 8–13 (Apple retired the address they used), so you can download the last iOS 12 versions of your apps. | [computershik's repo](https://computershik73.github.io/repo/) · copy in the release |
| **ReProvision Omnisette** (our fork of soh_satoh's ReProvision Reborn) | Re-signs sideloaded apps on the device with a free Apple ID, before their 7-day signature runs out. Preferably with a secondary Apple ID, see [its section](#reprovision-omnisette). | **Our repo: `https://1992ade.github.io/Versions_for_iOS12_Jailbreak_and_AppSync/`** · copy in the [release](../../releases/latest) |
| **WASendFix** (Aeneon) | Fixes **WhatsApp** directly on iOS 12 to 15.0.2, so it keeps working on these old versions. A cat-and-mouse game with WhatsApp: it can stop working at any time. | Not in the release: add the repo **`https://macthemes.me/`** in Sileo or Zebra, then install WASendFix · [Aeneon on GitHub](https://github.com/Aeneon) |

All of them install with **Sileo or Zebra** (or Cydia): add the repo in the
package manager and install from there, which brings updates. Some
tweaks only start working on an iPhone 5s after a forced restart that
follows their installation.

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
- **LocSim**: same screen as on iOS 15 (search bar, Andromeda's buttons, favourites,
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
Source of the version here: this repository's main branch
([how it is organised](docs/FIREGECKO-IOS12-SOURCE.md), [status](docs/FIREGECKO-IOS12-STATUS.md)).

✅ **Works, tested** on an iPhone 5s (iOS 12.5.8, jailbroken with Amethyst), and
on iOS 15. FireGecko for iOS 12 is Firefox for iOS 36's interface
(the last one for iOS 12), cleaned up and restyled like FireGecko, with the
same Gecko engine as the TrollStore version (Firefox 162): `FireGecko-<version>-iOS12-Jailbreak-AppSync.ipa` in the
[latest release](../../releases/latest). It needs **iOS 12.2 or later**
(iOS's own Swift runtime, which keeps the app lighter). On these old
phones, Home Screen web apps are the main point of the browser.

Which iOS versions it is for:

| You are on | FireGecko to use |
|---|---|
| iOS 12.2 – 13 | This version, on a jailbroken device with AppSync Unified. |
| iOS 14 | This version too, installed with **TrollStore** (no jailbreak needed), or with jailbreak + AppSync. FireGecko's TrollStore version is built on Firefox for iOS, which needs iOS 15. |
| iOS 15 and later | The [TrollStore version](https://github.com/1992Ade/firegecko). |

### Add a web app

1. Open the site in FireGecko and tap **•••** in the address bar.
2. Tap **Share**.
3. Pick **Add to Home Screen**. If you don't see it, slide the bottom row to
   the left.
4. Change the name if you like and tap **Add**. The icon appears on the Home
   Screen.

The web app opens full screen, with its own accounts and cookies, apart from
the browser. On iOS 12 and 13 its icon is a small app that needs AppSync
Unified. If iOS refuses to install it, FireGecko adds a shortcut instead, and
iOS asks for a confirmation each time you open it. The same steps are in the
app: *Settings → Show Tour*.

To remove a web app, delete its icon from the Home Screen like any app.

### What's new in 1.7.4

- **Heavy pages** (BlaBlaCar…) no longer flash, then stay white. iOS 12 only gave
  a page 121 MB on an iPhone 5s and stopped it beyond that. FireGecko raises this
  limit according to the device's memory: about 360 MB with 1 GB of memory.
- **A page iOS stopped** is opened again with its address and history. Reload did
  nothing before.
- **Changing page:** the previous page stays on screen until the new one is drawn,
  instead of a black or white flash.
- **Web apps** open without a confirmation (iOS 12 and 13), and going back to the
  browser is quick.
- **Leaving FireGecko** no longer makes iOS close it each time.
- **Keyboard:** the field you type in stays above it. Enter and Backspace no longer
  count twice at times with a hardware keyboard.
- **What sites see:** your device's languages, and the right identity from the first
  request of a link.
- **Engine:** Firefox 162.0.2, with Reynard's latest corrections.

### Differences with the TrollStore version

- **Interface:** Firefox 36's (2021). The later features of Firefox for iOS aren't
  there.
- **Web app icons:** small apps on iOS 12 and 13. On iOS 14 and later, this version
  uses a Home Screen shortcut.
- **Memory:** with 1 GB (iPhone 5s, 6), keep few tabs open. When memory runs short,
  iOS can close other apps, or stop a page, which FireGecko opens again.
- **Links from other apps** open in Safari: iOS has no default browser setting
  before iOS 14.

**A problem?** *Settings → Support → Diagnostic Journal* keeps the last events.
Read it before posting it: it holds the addresses you visited.

## ViPER Player

<img src="docs/icons/viper.png" width="96" align="right" alt="ViPER">

Main repository (iOS 14+, full documentation):
**[1992Ade/viper-ios](https://github.com/1992Ade/viper-ios)**.
Source of the version here: folder [`ViPER/`](ViPER/) of this repository.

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
- **Signing in on iOS 12**: email and Google work. Facebook is uncertain and
  Apple isn't possible: sign in on a more recent iPhone, then scan its **QR code**
  ([how](https://github.com/1992Ade/freegrindretro#signing-in-what-works-december-2026)).
- **New in 1.4**: messages wait for the network and leave by themselves, distant
  profiles can be reached again, the app says when a new version is out (and
  downloads the `.ipa` for Filza on iOS 12), and videos no longer stay black
  ([all changes](https://github.com/1992Ade/freegrindretro/blob/main/CHANGELOG.md)).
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

## ReProvision Omnisette

<img src="docs/icons/reprovision.png" width="96" align="right" alt="ReProvision Omnisette">

Source: branch [`reprovision`](../../tree/reprovision/ReProvision) of this
repository. A fork of
[ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn) (soh_satoh,
AGPLv3), which re-signs apps on the device with a free Apple ID.

✅ **Works, tested** on an iPhone 5s (iOS 12.5.8, January 2027): signing in with the
verification code, then signing and installing an app on the device. Automatic
re-signing before the 7 days, and the packages for iOS 15 and later, are not tested
yet.

> [!WARNING]
> **Preferably use a secondary Apple ID.** Your main one works too, but Apple once
> locked a tester's account with an early version: a password change unlocked it, and
> the same account has worked since. Don't insist after a refusal: the app allows 3 sign-ins a day.

- **Install it from our repo (iOS 12)**, to get the next versions as updates. In
  Sileo or Zebra, add this source, then install **ReProvision Omnisette**:

  ```
  https://1992ade.github.io/Versions_for_iOS12_Jailbreak_and_AppSync/
  ```

  Copy it rather than typing it: **capital letters matter**. Or open
  [the source's page](https://1992ade.github.io/Versions_for_iOS12_Jailbreak_and_AppSync/)
  on the iPhone and tap *Add to Sileo* or *Add to Zebra*.
  It only holds our own package for iOS 12 (rootful), not for rootless or RootHide
  jailbreaks, and it is updated with each release. It isn't signed: the package manager may say so.
- **Or the files** of the [release](../../releases/latest), opened with Sileo or Zebra:
  - `ReProvision-Omnisette-iOS12.deb`: iOS 12 (rootful);
  - `ReProvision-Omnisette-rootless_iphoneos-arm64.deb`: rootless jailbreaks on
    iOS 15 and later (Dopamine, palera1n), **not tested**;
  - `ReProvision-Omnisette-roothide_iphoneos-arm64e.deb`: RootHide on iOS 15 and
    later.
- **Updating with a file**: if Sileo shows *Install Identifier Mismatch*, install from
  our repo instead, open the `.deb` with Zebra, or uninstall the old version first.
- **Limits of a free Apple ID**: 3 signed apps at a time, for 7 days.
- **What changes**: it signs in with a machine identity made by a public anisette
  server (iloader's and SideStore's lists), as the current computer tools do, and it
  asks for the verification code inside the app.
- **Version 0.8.6**:
  - **Privacy:** 0.8.5 and older wrote the Apple ID and its sign-in tokens (not the
    password) to `/var/mobile/Documents/ReProvisionDebug.txt` and to the system log.
    This version doesn't, and deletes the file when it opens. **Update**, and don't
    share that file.
  - An `.ipa` opened with ReProvision no longer stays on "Loading...".
  - Errors that stopped the signing silently are shown, and an app is replaced only
    once the new one is signed.
  - The original sign-in screen is back, with its button above the keyboard.
- **Version 0.8.5**: the app gives Apple its own name, after Apple started answering
  **-20970** ("Your account information was entered incorrectly") to right accounts
  in late December 2026.
- **What the anisette server sees**: your IP address, a random identifier and the
  machine identity's data. Never the Apple ID, the password or the code.
- **If it fails**, send the code shown and
  `/var/mobile/Documents/ReProvision/anisette.txt` (no password in it).

---

## Files in the release

The [release](../../releases/latest) is rebuilt by GitHub Actions (on every
push, every day, or by hand): the apps are built from their folders here, and the
third-party files are fetched, so that everything is in one place:

| File | From | Licence |
|---|---|---|
| `TrollBox-<version>-iOS12-Jailbreak-AppSync.ipa` | [`TrollBox/`](TrollBox) (built here) | ours |
| `MYbloXXOriginal.pac`, `MYbloXXStevenBlack.pac`, `MYbloXXNoTemptation.pac`, `TrollBoxAdBlock-*-github.mobileconfig` | [`TrollBox/`](TrollBox) (built here) — Ad Blocking's GitHub source for the iOS 12 app | ours (StevenBlack hosts, MIT) |
| `FireGecko-<version>-iOS12-Jailbreak-AppSync.ipa` | [`tools/firegecko/ff36/`](tools/firegecko/ff36) (built here) over [Firefox for iOS 36](https://github.com/mozilla-mobile/firefox-ios) with the [Gecko engine](https://github.com/mozilla/gecko-dev) | MPL-2.0 (Firefox for iOS and Gecko, Mozilla); our changes also MPL-2.0 |
| `ViPER-Player-v<version>-iOS12-Jailbreak-AppSync.ipa` | folder [`ViPER/`](ViPER/) (built here, from [1992Ade/viper-ios](https://github.com/1992Ade/viper-ios)) | GPL-3.0; ViPERDSP non-commercial; VLC MPL-2.0 / GPL-2.0+ |
| `FreeGrindRetro-<version>.ipa` | [1992Ade/freegrindretro](https://github.com/1992Ade/freegrindretro/releases/latest) (built there, copied unchanged) | MIT; Agora video SDK under its own terms |
| `RetroBitchat-<version>.ipa` | [1992Ade/RetroBitchat](https://github.com/1992Ade/RetroBitchat/releases/latest) (built there, copied unchanged) | Unlicense (public domain); Monocypher CC0 / BSD-2, libsecp256k1 MIT |
| `Amethyst.ipa` | [staturnzz/amethyst](https://github.com/staturnzz/amethyst/releases) | MIT |
| `ai.akemi.appsyncunified_<version>_iphoneos-arm.deb` (rootful; from Karen's repo, or its newest GitHub release when the repo doesn't answer) | [Karen's repo](https://cydia.akemi.ai/) · [GitHub releases](https://github.com/akemin-dayo/AppSync/releases) (`iphoneos-arm64` for rootless jailbreaks) | GPLv3 |
| `ReProvision-Omnisette-iOS12.deb`, `ReProvision-Omnisette-rootless_iphoneos-arm64.deb`, `ReProvision-Omnisette-roothide_iphoneos-arm64e.deb` | branch [`reprovision`](../../tree/reprovision/ReProvision) (built here), from [ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn) | AGPLv3 |
| `ru.computershik.storeauthfix_<version>_iphoneos-arm.deb` | [computershik's repo](https://computershik73.github.io/repo/) | free tweak, copied unchanged with credit |

Install from their repos when you can: they bring updates. Linked only: **Filza**,
**Choicy** (no packaged build on GitHub), **AltServer** and **iloader** (computer apps).

## Credits

[Amethyst](https://github.com/staturnzz/amethyst) (staturnzz) ·
[unc0ver](https://unc0ver.dev/) (pwn20wnd, sbingner) ·
[AltStore / AltServer](https://github.com/altstoreio/AltStore) (Riley Testut, Shane Gill) ·
[SideStore](https://github.com/SideStore/SideStore) (SideStore team) ·
[AppSync Unified](https://github.com/akemin-dayo/AppSync) (akemin-dayo) ·
[StoreAuthFix](https://computershik73.github.io/repo/apps/ru.computershik.storeauthfix/) (computershik) ·
[ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn) (soh_satoh) ·
[Reynard Browser](https://github.com/minh-ton/reynard-browser) (Minh Ton) ·
[isideload / iloader](https://github.com/nab138/iloader) (nab138) ·
[Choicy](https://github.com/opa334/Choicy) (opa334) ·
Filza (TIGI Software).
Each app's own credits are in its main repository.
