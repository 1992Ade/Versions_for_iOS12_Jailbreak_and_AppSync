# TrollBox — iOS 12 source

Source of **TrollBox for jailbroken iOS 12 (AppSync)**, built by this
repository's workflow into `TrollBox-<version>-iOS12-Jailbreak-AppSync.ipa`
and `trollbox-pacd_<version>_iphoneos-arm.deb` (see the
[release](../../../releases/latest)).

- What it can't do compared with the TrollStore version, and how to install
  it: [../README.md → TrollBox](../README.md#trollbox).
- Every section, in detail: the main repository,
  [1992Ade/TrollBox](https://github.com/1992Ade/TrollBox).

This folder is a copy of TrollBox's former `ios12` branch: the same code as
the TrollStore version, built with `-DTB_LEGACY=1` and a deployment target of
iOS 12.0. Everything iOS 12-specific is behind `TB_LEGACY` or in
`TrollBox/TBCompat.*` (icon and colour shims, RGB colour picker),
`TrollBox/TWLegacyViewController.*` (Tweaks guide) and
`TrollBox/LSMainViewController.*` (LocSim rebuilt in UIKit).
