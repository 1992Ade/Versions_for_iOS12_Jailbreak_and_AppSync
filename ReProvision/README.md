# ReProvision Reborn — "Use this iPhone's Apple ID" (work in progress)

[ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn)
(soh_satoh, AGPLv3) re-signs sideloaded apps on a jailbroken device. As of
December 2026 its Apple ID sign-in fails. This branch adds a **Use this
iPhone's Apple ID** button to its sign-in screen: ReProvision asks iOS
(AuthKit) for the Xcode token of the Apple ID already signed in on the
device — silently first, then with iOS's own sign-in sheet if iOS needs the
password or a 2FA code. ReProvision never sees the password.

- `src/`: ReProvision Reborn's source (`UPSTREAM` gives the commit) with the
  changes: `Shared/libProvision/Apple Services/RPVLoginFallbackImpl.m`
  (device account), `RPVAuthentication`, `EEAppleServices`,
  `RPVAccountChecker`, `iOS/Account/RPVAccountViewController.m` (button),
  `Shared/entitlements.xml` (AuthKit and Apple account access).
- Built by `.github/workflows/reprovision-ios12.yml` (artifact
  `ReProvision-Reborn-deb`, rootful `iphoneos-arm`).

Licence: AGPLv3 (`src/LICENSE`), like the original.
