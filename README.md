# iPhone Launcher

A small macOS app that keeps your sideloaded iPhone apps alive with a **free Apple account**.

Apps installed with a free account expire after **7 days**. iPhone Launcher finds your `.ipa` files, re-signs them with your own Apple ID (the one signed in to Xcode) and reinstalls them before they expire — **without losing your app data**.

## Features

- **iPhone detection** — shows whether your iPhone is connected (USB or network).
- **Library** — scans Downloads, Desktop, Documents and a folder of your choice for `.ipa` files, with icons. Keeps only the newest version of each app.
- **One-click install / renew** — a fresh 7-day profile on every install; updates in place so saves are kept.
- **Auto-renew** — renews apps that expire in less than 2 days as soon as the iPhone is detected.
- **Personal Hotspot mode** — on networks that isolate devices (eduroam, dorms…), the app can switch the Mac to the iPhone's Personal Hotspot 1 day before expiry, renew, then go back to your usual network.
- **Menu bar app** — closing the window keeps it running in the menu bar (~50 MB of RAM, ~0% CPU when idle).
- **Automatic updates** — checks this repository's releases; one click downloads the new version, replaces the app and relaunches it.
- **3 languages** — English, French, Russian (Settings → General → Language).
- **Setup guide** — on first launch, checks Xcode, your Apple ID, the iPhone pairing and Developer Mode, and walks you through anything missing with short animated demos (Settings → Show setup guide to see it again).

## Requirements

The app checks these for you on first launch and shows a step-by-step guide.


- macOS 15 or later, Apple Silicon
- Xcode, signed in with your Apple ID (Xcode › Settings › Accounts)
- Your iPhone paired with the Mac once, with Developer Mode on

## Free account limits

Apple allows **3 apps** signed with a free account on a device at the same time. The library itself has no limit. The [Apple Developer Program](https://developer.apple.com/programs/) removes the limit and makes apps last 1 year.

## Build from source

```bash
./build.sh
```

This creates `iPhone Launcher.app` in the project folder. If an "Apple Development" certificate is in your keychain, the app is signed with it (so macOS keeps the Accessibility permission between builds); otherwise it's signed ad-hoc.

## Personal Hotspot mode

1. Settings → Personal Hotspot → turn on **Renew via Personal Hotspot** and pick your iPhone's network.
2. Click **Allow…** and turn on *iPhone Launcher* in System Settings → Privacy & Security → Accessibility. The app clicks your iPhone in the Wi-Fi menu, like you would by hand.
3. Keep the Wi-Fi icon in the menu bar and Bluetooth on.

## How it works

- `xcrun devicectl` lists devices and installs apps.
- A tiny template Xcode project (`Stub/`) is built with `-allowProvisioningUpdates` to get a provisioning profile for each bundle ID from your account.
- The `.ipa` is unzipped, extensions are removed, the profile is embedded, and everything is re-signed with `codesign`.
