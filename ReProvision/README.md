# ReProvision Omnisette

A fork of [ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn)
(soh_satoh, AGPLv3), which re-signs sideloaded apps on a jailbroken device with a
free Apple ID. Apple has been refusing its sign-in since autumn 2026: this fork
repairs it. **Tested** on an iPhone 5s (iOS 12.5.8, January 2027): signing in, signing
and installing an app. Automatic re-signing and the packages for iOS 15 and later
are not tested yet.

> [!WARNING]
> **Preferably use a secondary Apple ID.** Your main one works too, but Apple once
> locked a tester's account with an early version: a password change unlocked it, and
> the same account has worked since. The app allows 3 sign-ins a day; don't insist after a refusal.

## What changes

- **Machine identity** made by a public anisette v3 server and kept in the keychain
  (`src/Shared/libProvision/Apple Services/RPVAnisette.m`), never this iPhone's own
  under a Mac's name.
- **One sign-in** per attempt, with the verification code (trusted devices or text
  message) asked inside the app (`RPVLoginImpl.m`,
  `src/iOS/Account/RPVAccountViewController.m`).
- **0.8.6**: requests, answers and tokens are no longer written to
  `/var/mobile/Documents/ReProvisionDebug.txt` and to the system log, and the old
  file is deleted; an `.ipa` opened directly is handled (it stayed on
  "Loading..."); errors that stopped the signing silently are reported; an app
  from another account is removed only once the new one is signed.
- **0.8.5**: the app gives Apple its own name, as isideload does since 31 December
  2026, after error -20970. Apple's refusals are explained as they are.

`/var/mobile/Documents/ReProvision/anisette.txt` lists the steps of a sign-in,
without the password or the code.

## Build

`.github/workflows/reprovision-ios12.yml` builds three packages, then the release
[`latest`](../../../releases/latest) takes them: `ReProvision-Omnisette-iOS12.deb`
(rootful), `ReProvision-Omnisette-rootless_iphoneos-arm64.deb` (iOS 15 and later, not
tested) and `ReProvision-Omnisette-roothide_iphoneos-arm64e.deb` (RootHide, iOS 15
and later). `UPSTREAM` gives the commit `src/` comes from.

Licence: AGPLv3 (`src/LICENSE`), like the original.
