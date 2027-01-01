# ReProvision Omnisette (test build)

A fork of [ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn)
(soh_satoh, AGPLv3), which re-signs sideloaded apps on a jailbroken device with a
free Apple ID. Apple has been refusing its sign-in since autumn 2026: this fork
repairs it. **The sign-in has not been confirmed with a real account yet.**

> [!WARNING]
> **Use a secondary Apple ID, never your main one.** Apple locked a tester's
> account. The app allows 3 sign-ins a day; don't insist after a refusal.

## What changes

- **Machine identity** made by a public anisette v3 server and kept in the keychain
  (`src/Shared/libProvision/Apple Services/RPVAnisette.m`), never this iPhone's own
  under a Mac's name.
- **One sign-in** per attempt, with the verification code (trusted devices or text
  message) asked inside the app (`RPVLoginImpl.m`,
  `src/iOS/Account/RPVAccountViewController.m`).
- **0.8.5**: the app gives Apple its own name, as isideload does since 31 December
  2026, after error -20970. Apple's refusals are explained as they are, and
  **Sign In** is also at the top of the screen, above the keyboard.

`/var/mobile/Documents/ReProvision/anisette.txt` lists the steps of a sign-in,
without the password or the code.

## Build

`.github/workflows/reprovision-ios12.yml` builds two packages, then the release
[`latest`](../../../releases/latest) takes them: `ReProvision-Omnisette-iOS12.deb`
(rootful) and `ReProvision-Omnisette-roothide_iphoneos-arm64e.deb` (RootHide,
iOS 15 and later). `UPSTREAM` gives the commit `src/` comes from.

Licence: AGPLv3 (`src/LICENSE`), like the original.
