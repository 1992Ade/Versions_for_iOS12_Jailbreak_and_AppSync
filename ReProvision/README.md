# ReProvision Reborn — "Use this iPhone's Apple ID" (work in progress)

[ReProvision Reborn](https://github.com/sohsatoh/ReProvision-Reborn)
(soh_satoh, AGPLv3) re-signs sideloaded apps on a jailbroken device. As of
December 2026 its own Apple ID form fails. This branch replaces that form with
a single **Use this iPhone's Apple ID** screen: ReProvision takes the Apple ID
already signed in on the device and opens **iOS's own sign-in sheet** (the
account prefilled) for the password and 2FA; iOS hands back the credentials,
which feed ReProvision's normal, working developer-services login. The person
never types into ReProvision's own fields. If no Apple ID is signed in, the
screen points them to Settings → iCloud first.

iOS 12 does not give a third-party app a developer (Xcode) token for the device
account, so this uses the password iOS returns (`AKRawPassword`) rather than a
token. The diagnostic file `/var/mobile/Documents/ReProvision/device-login.txt`
lists what AuthKit returned (keys only, no secrets).

- `src/`: ReProvision Reborn's source (`UPSTREAM` gives the commit) with the
  changes: `Shared/libProvision/Apple Services/RPVLoginFallbackImpl.m`
  (device account), `RPVAuthentication`, `EEAppleServices`,
  `RPVAccountChecker`, `iOS/Account/RPVAccountViewController.m` (button),
  `Shared/entitlements.xml` (AuthKit and Apple account access).
- Built by `.github/workflows/reprovision-ios12.yml` (artifact
  `ReProvision-Reborn-deb`, rootful `iphoneos-arm`).

Licence: AGPLv3 (`src/LICENSE`), like the original.
