<p align="center">
  <img src="assets/icon_readme.png" alt="Akkoro" width="220" />
</p>

<h1 align="center">Akkoro</h1>

<p align="center">
  Every app you ship, one menu bar icon.<br>
  Review status, downloads, sales and ratings without opening App Store Connect.
</p>

<p align="center">
  <a href="#everything-it-does">Features</a> ·
  <a href="#private-by-default">Privacy</a> ·
  <a href="#what-you-need">Requirements</a> ·
  <a href="#install">Install</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 and newer">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-orange" alt="Built with SwiftUI">
  <img src="https://img.shields.io/badge/status-in%20development-blue" alt="In development">
</p>

<p align="center">
  <img src="assets/screens/today.png" width="196" alt="Today tab with the rejected app on top and the others below">
  <img src="assets/screens/apps.png" width="196" alt="Apps tab listing each app with its version and review status">
  <img src="assets/screens/numbers.png" width="196" alt="Numbers tab with downloads per day and sales per app">
  <img src="assets/screens/reviews.png" width="196" alt="Reviews tab with the latest ratings">
</p>

<p align="center"><sub>Screenshots use made-up apps, with figures hidden. The interface is currently in Brazilian Portuguese.</sub></p>

With more than one app published, knowing what is in review, what was rejected and what sold means clicking through App Store Connect app by app. Akkoro keeps that one click away, with no server and no account of its own.

## Everything it does

### Status

- **What needs you first.** Rejected versions, and approved ones waiting for release, show up on top.
- **A quiet icon.** It stays neutral until something needs you, then turns red.
- **Every version.** Where each app is: draft, waiting, in review, approved or live.
- **Choose your icon.** Six menu bar glyphs.

### Numbers

- **Downloads and sales.** 1, 7 and 30 days, in total and per app.
- **One currency.** Sales from every country are converted and added up, in US dollars by default, or reais or euros.

### Reviews

- **Latest ratings.** Recent comments from all your apps in one list.

## Private by default

The App Store Connect key is stored in the macOS Keychain and is only used to sign requests sent to Apple. There is no telemetry and no server in the middle. The only other request fetches exchange rates from [ExchangeRate-API](https://www.exchangerate-api.com) and carries no account data.

## What you need

- macOS 14 or newer
- Xcode, to build it
- An App Store Connect API key (Issuer ID, Key ID and `.p8` file) and your vendor number

## Install

```sh
git clone https://github.com/d4nielantoni/akkoro.git
cd akkoro
./build.sh
```

It builds the app, installs it in `/Applications` and opens it. Then add your key in **Settings → Accounts**.

## Roadmap

Google Play support and an English interface.
