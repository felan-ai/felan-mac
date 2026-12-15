# Felan for Mac

A menu bar app for [Felan Code](https://github.com/felan-ai/felan) on macOS.
It shows the daemon's state, the sessions that need you or are running, and
the limits of your subscriptions. Clicking a session opens it in your
terminal, and holding right ⌥ lets you talk to your sessions through Felan
Voice.

This repository contains the Swift app and its design mock.

## Building the app

Use macOS 26 or later and Xcode 27 with Swift 6.2 or later. Install
[Felan Code](https://github.com/felan-ai/felan) to use sessions and voice.

```bash
swift build          # Build the Swift package
swift test           # Run the tests
./scripts/run.sh     # Install a debug build in ~/Applications and open it
./scripts/bundle.sh  # Build and sign the release bundle at build/Felan.app
```

Click the Felan icon in the menu bar to open the panel. Use `⌘,` while the
panel is open to show Settings. The local bundle has an ad-hoc signature
for development and is not notarized.

[docs/release.md](docs/release.md) describes how to sign, notarize and
package the app for download.

macOS refuses notification permission to the app when it runs from
`build/`, so use `run.sh`, which installs the app in `~/Applications`.

macOS ties the microphone, Accessibility and other permissions to the
app's signature. An ad-hoc signature changes with every build, so each
rebuild loses them. `run.sh` signs with your "Apple Development"
certificate when your keychain has one, and `FELAN_SIGN_IDENTITY` picks
another certificate. If Felan is switched on in Accessibility but the key
doesn't work, the entry belongs to an older signature. Remove Felan from
the list and allow it again.

## Design mock

Clone the repository and open `design/felan-mac-app.html` in Chrome. GitHub
shows the file as source only. The page draws a macOS 26 desktop at real size
with the app in its menu bar. The bar at the bottom switches between scenes,
such as a voice call, first run, Settings and a terminal that fails to open.
Hold right ⌥ on your keyboard to talk, and double-tap it to start or end a
call. Sessions, speech and the terminal window are stand-ins.

Below the desktop, the page covers how to build the app, how it opens a
session in herdr, WezTerm, Terminal, iTerm2 or a custom command, and what
Felan has to change first.

## Plan

- Swift 6 and SwiftUI in an AppKit shell, for macOS 26 or later.
- The app connects to the Felan daemon's local socket, as the
  [Omarchy panel](https://github.com/felan-ai/omarchy-agent) does, and to the
  voice engine that `felan voice --background` starts. Logins, calls and
  sessions stay in Felan.
- It ships as a signed, notarized download and a Homebrew cask.

The first release has the menu bar icon, searchable sessions, limits,
notifications, daemon controls and voice. Reading a session and typing into
it inside the panel come later.

## Editing the mock

The page is built from `design/mock`. Edit `page.html`, `mock.css` and
`mock.js`, then run:

```bash
python3 design/mock/build.py
```

The build needs macOS, the Xcode command line tools and Pillow, because it
renders the icons from the SF Symbols on your Mac. To add an icon, add its
symbol name to `design/mock/symbols.txt`. `python3 design/mock/wallpaper.py`
redraws the two wallpapers and also needs NumPy.

The icons are Apple's SF Symbols. Apple licenses them only for mock-ups of
user interfaces for software that runs on Apple platforms, so don't extract
them from the page for any other use. The repository doesn't keep them as
separate files.

## License

MIT, except the SF Symbols in the built page, which remain Apple's.
