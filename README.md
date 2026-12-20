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
| <img src="docs/icons/trollbox.png" width="64" alt="TrollBox"> | **TrollBox** | TrollStore utilities toolbox: LocSim, Ad Blocking, Reclaim, App Repack, Badge Color, ResSetter, Supervise… | ✅ Test build — [download](../../releases/latest) · [details](#trollbox) | [1992Ade/TrollBox](https://github.com/1992Ade/TrollBox) |
| <img src="docs/icons/firegecko.png" width="64" alt="FireGecko"> | **FireGecko** | Gecko web browser with the Firefox interface and Home Screen web apps | 🚧 In progress — [details](#firegecko) | [1992Ade/firegecko](https://github.com/1992Ade/firegecko) |
| <img src="docs/icons/viper.png" width="64" alt="ViPER"> | **ViPER Player / ViPER4iOS** | ViPER4Android's audio effects on iOS | 💭 Considered, not started — [details](#viper-player--viper4ios) | [1992Ade/viper-ios](https://github.com/1992Ade/viper-ios) |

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
- **On the iPhone (recommended):** install the original
  **[ReProvision](https://github.com/Matchstic/ReProvision)** (Matt Clarke,
  AGPLv3; archived in 2021 but still working; its README documents how it
  works). Its repo (`repo.incendo.ws`) is offline, so
  [this repository's release](../../releases/latest) carries its last
  version, **0.5.2**, from the Internet Archive's copy of that repo:
  install the .deb with Filza. ReProvision Reborn (the Packix fork) is no
  longer available. Sign in with your Apple ID (an app-specific password if
  two-factor authentication is on), then **install `Amethyst.ipa` again
  from ReProvision** (open the .ipa from Safari or Filza and share it to
  ReProvision): the apps it installed are re-signed **automatically in the
  background**, with no computer.
  - It only re-signs **while the device is jailbroken**. After a reboot the
    signature keeps its remaining days: open Amethyst, jailbreak, and
    ReProvision renews it. As long as you re-jailbreak within 7 days of a
    reboot, the app never expires, so in practice it is permanent.
  - **Also install `com.rockylabs.reprovisionfix` (ReProvision Fix, from
    this release).** Since autumn 2026 Apple's sign-in service answers
    HTTP 503 (or 403 at the code step) to the computer ReProvision 0.5.2
    presents to it (a 2019 Mac); Plume Impactor, Sideloadly and the others
    were hit the same way. This tweak presents a current Mac instead, tries
    the next identity of its list when Apple refuses one, and writes
    Apple's answers to `/var/mobile/Documents/ReProvisionFix.log` (no
    password, no token). If Apple changes its rules again, the list can be
    replaced without a new build: an `Identities` array of `{ ClientInfo,
    UserAgent, Name }` in
    `/var/mobile/Library/Preferences/com.rockylabs.reprovisionfix.plist`.
    Source: [`ReProvisionFix/`](ReProvisionFix).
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
2. Install **ReProvision** (the .deb from this release, with Filza), sign in, then **install the
   unc0ver .ipa again from ReProvision**. From then on it is re-signed automatically, as described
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
2. Send it to the iPhone (LocalSend, or AirDrop → **Filza**), tap it in
   Filza → **Install**, then respring.

## 4. Install our apps

1. Download the app's `.ipa` (and its `.deb`, if any) from the
   [release](../../releases/latest).
2. Send the files to the iPhone:
   - **LocalSend** (if installed in step 2): send from the computer; open
     LocalSend's folder in Filza.
   - **AirDrop** (from a Mac): choose **Filza**; Filza keeps received files
     in `/var/mobile/Documents/Inbox/`.
3. In Filza, tap the `.ipa` → **Install**. For a `.deb`: tap it →
   **Install**, then respring if asked.

---

## TrollBox

<img src="docs/icons/trollbox.png" width="96" align="right" alt="TrollBox">

Main repository (full documentation of every section):
**[1992Ade/TrollBox](https://github.com/1992Ade/TrollBox)**.

- **File**: `TrollBox-<version>-iOS12-Jailbreak-AppSync.ipa`.
- **iOS**: 12 (tested on iPhone 5s, iOS 12.5.8, Amethyst). It also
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
- **Kill All**: no Home Screen widget (iOS 14+) and no *Close all apps*
  button in the app. The kill-all tweaks we tried on iOS 12 (KillApps,
  CloseAll, XSwitcher, KillX) don't work or crash SpringBoard, so this
  repository ships its own: **TrollBox Close All**
  (`com.rockylabs.trollbox.closeall`, [`TrollBox/CloseAllTweak`](TrollBox/CloseAllTweak)),
  a red *Close all* button centred at the bottom of the app switcher that
  ends every app (as swiping its card up does) and clears the switcher in
  one tap. Install
  it from Reclaim → *Kill All in the app switcher*, or with its `.deb` from
  the [release](../../releases/latest), then respring.
- **LocSim**: same screen as on iOS 15 (Andromeda's buttons, favourites,
  remembered pin and spoof), rebuilt in UIKit — SwiftUI doesn't exist on
  iOS 12.
- **Ad Blocking**: same as TrollBox v2.4 — three levels, **MYbloXX** (the
  original MYbloXX list, Facebook/Instagram login allowed), **StevenBlack**
  (StevenBlack's list alone, recommended) and **No temptation** (+ fake news,
  gambling, adult, social), read from this repository's release
  (`…/releases/download/latest/<file>`) or served locally **by TrollBox
  itself** (no separate service: it keeps running when TrollBox is closed;
  after a restart, open TrollBox once). Installing the profile takes effect
  right away (only removing it needs a restart). *Test the list* (Profile
  section) checks that the list is served and blocks.
- **Badge Color**: colour picked with RGB sliders (the system colour picker
  is iOS 14+). The shape (square → circle) is drawn at the badge's real size
  on iOS 12.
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

## ViPER Player / ViPER4iOS

<img src="docs/icons/viper.png" width="96" align="right" alt="ViPER">

Main repository: **[1992Ade/viper-ios](https://github.com/1992Ade/viper-ios)**.

💭 **Considered, not started.** The main version needs iOS 14. An iOS 12
version would be published here, with its limitations, if it is ported.

---

## Files in the release

The [release](../../releases/latest) is rebuilt by GitHub Actions (on every
push, every day, or by hand): the apps are built from their folders here, and the
third-party files are fetched, so that everything is in one place:

| File | From | Licence |
|---|---|---|
| `TrollBox-<version>-iOS12-Jailbreak-AppSync.ipa` | [`TrollBox/`](TrollBox) (built here) | ours |
| `com.rockylabs.trollbox.closeall_<version>_iphoneos-arm.deb` (TrollBox Close All) | [`TrollBox/CloseAllTweak`](TrollBox/CloseAllTweak) (built here) | ours |
| `MYbloXXOriginal.pac`, `MYbloXXStevenBlack.pac`, `MYbloXXNoTemptation.pac`, `TrollBoxAdBlock-*-github.mobileconfig` | [`TrollBox/`](TrollBox) (built here) — Ad Blocking's GitHub source for the iOS 12 app | ours (StevenBlack hosts, MIT) |
| `FireGecko-Jailbreak-AppSync.ipa` (once published) | branch [`firegecko`](../../tree/firegecko) (built here) | ours |
| `Amethyst.ipa` | [staturnzz/amethyst](https://github.com/staturnzz/amethyst/releases) | MIT |
| `ai.akemi.appsyncunified_<version>_iphoneos-arm.deb` (when Karen's repo answers GitHub's servers) | [Karen's repo](https://cydia.akemi.ai/) · [source](https://github.com/akemin-dayo/AppSync) | GPLv3 |
| `ru.computershik.storeauthfix_<version>_iphoneos-arm.deb` | [computershik's repo](https://computershik73.github.io/repo/) | free tweak, copied unchanged with credit |
| `com.matchstic.reprovision_<version>_iphoneos-arm.deb` (ReProvision 0.5.2, the last release; its repo is offline, so this is the Internet Archive's copy) | Matt Clarke's repo (offline) via the [Internet Archive](https://web.archive.org/web/2021/https://repo.incendo.ws/) · [source](https://github.com/Matchstic/ReProvision) | AGPLv3 |
| `com.rockylabs.reprovisionfix_<version>_iphoneos-arm.deb` (ReProvision Fix) | [`ReProvisionFix/`](ReProvisionFix) (built here) | ours |

Install from their repos when you can: they bring updates. Linked only:
**Filza**,
**Choicy** (no packaged build on GitHub), **Plume Impactor** (desktop app).

## Credits

[Amethyst](https://github.com/staturnzz/amethyst) (staturnzz) ·
[unc0ver](https://unc0ver.dev/) (pwn20wnd, sbingner) ·
[Plume Impactor](https://github.com/khcrysalis/PlumeImpactor) (khcrysalis) ·
[AppSync Unified](https://github.com/akemin-dayo/AppSync) (akemin-dayo) ·
[ReProvision](https://github.com/Matchstic/ReProvision) (Matt Clarke) ·
[StoreAuthFix](https://computershik73.github.io/repo/apps/ru.computershik.storeauthfix/) (computershik) ·
[Choicy](https://github.com/opa334/Choicy) (opa334) ·
Filza (TIGI Software).
Each app's own credits are in its main repository.
