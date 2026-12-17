# FireGecko for iOS 12 (Jailbreak + AppSync) — source

This branch holds the source of **FireGecko's iOS 12 version**: Gecko built
for iOS 12 with Xcode 16, packaged for jailbroken devices with AppSync
Unified. It is a copy of [FireGecko](https://github.com/1992Ade/firegecko)
(the TrollStore version for iOS 15 and later) adapted to iOS 12; see that
repository for how FireGecko works, its features and its credits —
FireGecko is built on Firefox for iOS and on Reynard's Gecko port
([minh-ton/reynard-browser](https://github.com/minh-ton/reynard-browser)).

Installation, the jailbreak tutorial and this version's limitations are in
this repository's [main page](https://github.com/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync).

**Status:** test build. The workflow *FireGecko for iOS 12* builds Gecko for
iOS 12 (only when the engine or its patches change) and produces
`FireGecko-iOS12-Test.ipa` as a workflow artifact.

Where the iOS 12 changes are:
- `tools/firegecko/ios12-test/`: the test app and its packaging (helper
  extension declared as a share extension, since `com.apple.ar.viewer` only
  exists from iOS 13);
- `.github/workflows/firegecko-ios12.yml` and the `ios12` variant of
  `build-gecko.yml`.
