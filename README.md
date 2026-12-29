<p align="center">
  <img src="assets/icon_readme.png" alt="Akkoro" width="220" />
</p>

<h1 align="center">Akkoro</h1>

<p align="center">
  Your App Store apps, one menu bar icon.<br>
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
</p>

<p align="center">
  <img src="assets/screens/today.png" width="196" alt="Today tab with the rejected app on top and the others below">
  <img src="assets/screens/apps.png" width="196" alt="Apps tab listing each app with its version and review status">
  <img src="assets/screens/numbers.png" width="196" alt="Numbers tab with downloads per day and sales per app">
  <img src="assets/screens/reviews.png" width="196" alt="Reviews tab with the latest ratings">
</p>

<p align="center"><sub>Screenshots show sample data: versions, statuses and reviews are made up, and figures are hidden.</sub></p>

With more than one app published, knowing what is in review, what was rejected and what sold means clicking through App Store Connect app by app. Akkoro is a macOS menu bar app that keeps all of it one click away.

## Everything it does

### Status

- **What needs you first.** Rejected versions, and approved ones waiting for release, show up on top.
- **An icon that tells you.** Red for a rejection, blue when Akkoro has an update, green for a fresh approval (until you open the panel), orange while something is in review, neutral otherwise. Hover it to see why.
- **Where each app is.** The current version and its state: draft, waiting, in review, approved, rejected or live.
- **The next step.** Open an app to see what to do now, with a link to it in App Store Connect.
- **Always current.** Refreshes when you open it and every 15 minutes.
- **Make it yours.** Six menu bar icons, and open at login if you want.

### Numbers

- **Downloads and sales.** 1, 7 and 30 days, in total and per app.
- **One currency.** Sales from every country are converted and added up, in US dollars by default, or reais or euros.

### Reviews

- **Latest ratings.** Recent comments from all your apps in one list.

### Submit for review
When a processed build is waiting, send it to Apple from the menu bar: pick a saved message (one text per store language), check the summary and confirm. Needs a key with the Admin or App Manager role. Nothing is submitted without your confirmation.

### Release robot
If you run a release script of your own on this Mac, a Robot tab shows what it did for each app and lets you run it now or pause it. It looks for `~/.app-release-robot/run.sh`, its LaunchAgent and `~/Library/Logs/app-release-robot.log`.

## Private by default

The App Store Connect key is stored in the macOS Keychain and is only used to sign requests sent to Apple. There is no telemetry, no server in the middle and no Akkoro account. The only other request fetches exchange rates from the open [exchange-api](https://github.com/fawazahmed0/exchange-api) project and carries no account data.

## Languages

English and Brazilian Portuguese, following the language of your Mac.

## What you need

- macOS 14 or newer
- Xcode, to build it
- An App Store Connect API key (Issuer ID, Key ID and `.p8` file)
- Your vendor number, for downloads and sales (in App Store Connect, under Payments and Financial Reports)

## Install

```sh
brew trust d4nielantoni/tap
brew install --cask d4nielantoni/tap/akkoro
```

Or download the zip from the [latest release](https://github.com/d4nielantoni/akkoro/releases/latest) and drag Akkoro to Applications. The app is signed and notarized by Apple.

To build it yourself:

```sh
git clone https://github.com/d4nielantoni/akkoro.git
cd akkoro
./build.sh
```

It builds the app, installs it in `/Applications` and opens it. Click the icon in the menu bar and open **Settings**. A three-step guide opens Apple's pages, finds the key file and takes the two codes.

## License

[MIT](LICENSE)
