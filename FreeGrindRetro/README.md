# Free Grind Retro (iOS 12+)

Native, unofficial Grindr client for old iPhones (iPhone 5s, 6, 6 Plus… on iOS 12), for jailbroken devices with AppSync Unified.

It is not a port of the Free Grind / Open Grind interface: those run in a WebView that iOS 12 cannot display. Free Grind Retro keeps the **features** with its own native UIKit interface, and reuses the part that matters most, the network layer:

- **Core** (`core/`, Rust): Open Grind's [grindr.rs](https://git.opengrind.org/open-grind/grindr.rs) library (MIT), the one Open Grind itself runs on: sign-in, token refresh, request fingerprint, real-time WebSocket, signed media uploads. When Open Grind fixes the API, updating the `grindr` crate brings the fix here.
- **App** (`App/`, Objective-C, UIKit): written for iOS 12, light on memory.

## Features

| Area | What works |
|---|---|
| Sign-in | Email and password, Google, Apple, Facebook (the same web flows as Open Grind) |
| Browse | Nearby grid, location on a map (drop a pin to move there, or use GPS; saved places), infinite scroll, filters (online, photo, face, album, new, Right Now, favorites, age), 3–5 columns |
| Profiles | Photos, details, distance, tap, favorite, private note, block, report |
| **Shared albums** | Albums a profile shared with you, listed on their profile and opened from chat (Free Grind feature, absent from Open Grind) |
| **Photo saving** | Save public profile photos and ordinary chat photos to Photos (Free Grind feature) |
| Chats | Inbox with pin, mute, delete; real-time conversation; text, photo, view-once photo, voice message, GIF (GIPHY), gaymoji, album sharing, location; unsend, delete for me, react; voice and video playback |
| Interest | Taps received, viewers |
| Right Now | Nearby feed; create, edit and hide your post (text, photo, hosting, location sharing) |
| Me | Edit profile, profile photos (add, order, remove), albums (create, rename, delete, add photos), account and privacy settings (incognito, hide views, approximate distance…), blocked list |
| Notifications | Real time or periodic (see below) |

Not saved on purpose: view-once photos and the content of albums other people share with you stay in the app, as their senders intended.

## Notifications

Grindr only sends push notifications to its own app, so Free Grind Retro offers two modes in **Me**:

- **Real-time notifications**: the app keeps running in the background with a silent audio session, its WebSocket stays open and every message is notified immediately; the inbox is also checked every minute in case the connection dropped. Costs battery; iOS may still close the app when memory runs low (1 GB iPhones).
- **Notifications** (periodic): iOS wakes the app for background fetch (every 15 minutes or more, at the system's discretion), it checks the inbox and notifies new messages.

Account creation is not available, as in Open Grind: create the account in the official app or on web.grindr.com.

## Install

1. Jailbreak and AppSync: see the main README of this repository.
2. Download `FreeGrindRetro-<version>-iOS12.ipa` from the [free-grind-retro release](../../releases/tag/free-grind-retro).
3. Open it in Filza and install.

The same .ipa also installs with TrollStore on iOS 14–17 (no jailbreak needed); both notification modes work there too.

## Build

GitHub Actions (`.github/workflows/free-grind-retro.yml`) builds the Rust core for `aarch64-apple-ios` with an iOS 12.0 deployment target, fetches Open Grind's Google sign-in relay, builds the app with Theos (iOS 16.5 SDK, deployment target 12.0) and publishes the `.ipa`.

## Credits

- [Open Grind](https://git.opengrind.org/open-grind/open-grind) and [grindr.rs](https://git.opengrind.org/open-grind/grindr.rs), Open Grind Governance and contributors (MIT): API library, sign-in flows (`Resources/oauth_init.js`), endpoint reference.
- [Free Grind](https://github.com/imaoreo/free-grind) by imaoreo (MIT): name, icon, colors, album and photo-saving features.

Not affiliated with or endorsed by Grindr LLC. Using an unofficial client may break Grindr's Terms of Service; your account could be restricted.
