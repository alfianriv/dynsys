# DynSys

**Dynamic Island for every Mac, notch or not.**

DynSys lives in your MacBook's notch (or a virtual one on a Mac mini, older MacBooks and external
displays) and turns it into a live, animated hub: music with synced lyrics, timers, clipboard
history, a file shelf, coding-agent status, notifications and more. Native SwiftUI, free and open
source.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black) ![Swift](https://img.shields.io/badge/Swift-5.9-orange) ![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue)

## Features

**Island**
- Hugs the hardware notch, or draws a virtual one where there is none
- Hover or click to expand; spring animations, staggered content, magnetic cursor pull
- Glass (Liquid Glass on macOS 26) or classic black, adjustable tint, 8 accent colors
- Hides itself when an app goes fullscreen

**Music**
- Now Playing from any app, browsers included (YouTube, SoundCloud, Spotify web…)
- Synced lyrics from [LRCLIB](https://lrclib.net), artwork glow, scrubber, playback controls

**Live activities** (shown beside the notch)
- Volume & brightness HUD replacing the system one
- Timer / stopwatch, downloads in progress, next meeting countdown
- Charger plugged in, low battery, Bluetooth devices, mic/camera in use
- Claude Code & Codex sessions: working, needs input, done
- macOS notifications and Android notifications, dropping out of the notch like a liquid drop

**Tabs**
- **Home**: clock, weather, up next, world clocks
- **Music**, **Timer**, **Clipboard** (search, pin, skips password-manager items)
- **Shelf**: drag files onto the notch, drag them out later, AirDrop
- **Agents**: every coding-agent session at a glance
- **Tools**: keep awake, dark mode, hide desktop icons, mic mute, Focus, camera mirror, screenshot,
  lock, unit & currency converter (`100 usd to idr`, `5 km to mi`)

**Screenshot**: ⌘⇧2, drag a rectangle; copied, saved and parked on the shelf.

## Download

Grab the latest `DynSys-x.y.z.dmg` from [Releases](https://github.com/alfianriv/dynsys/releases),
open it and drag DynSys into Applications.

DynSys is free and not notarized by Apple, so macOS blocks the first launch. Either:

- open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to DynSys, or
- run once in Terminal: `xattr -dr com.apple.quarantine /Applications/DynSys.app`

## Build from source

Requires macOS 14+ and the Command Line Tools (`xcode-select --install`). Xcode is not needed.

```sh
git clone https://github.com/alfianriv/dynsys.git
cd dynsys
./build.sh
```

`build.sh` builds the MediaRemote adapter (needs `cmake`, installed via Homebrew if missing),
compiles with Swift Package Manager, assembles and ad-hoc signs `DynSys.app`, installs it to
`~/Applications` and launches it.

| Command | Result |
|---|---|
| `./build.sh` | Release build, installed to `~/Applications` and launched |
| `./build.sh debug` | Debug build with self-checks, installed and launched |
| `./build.sh dmg` | Universal (Apple silicon + Intel) build packaged as `build/DynSys-<version>.dmg`, nothing installed |

On first launch, onboarding walks through each permission. Everything is optional: a feature
just stays off without its permission.

| Permission | Used for |
|---|---|
| Accessibility | Volume/brightness HUD, media keys, reading notification banners |
| Screen Recording | Screenshots |
| Calendar | Up next, meeting countdown |
| Location | Weather |
| Camera | Mirror |
| Bluetooth | Device connect alerts |
| Automation | Spotify/Music fallback when the adapter isn't built |

`build.sh` creates a self-signed certificate, "DynSys Local Signing", in your login keychain on
first run and signs every build with it, so permissions survive rebuilds. If a permission still
looks on but doesn't work (e.g. after older ad-hoc builds), remove DynSys from that list in
System Settings › Privacy & Security with "−" and add it again.

Prefer Xcode? `brew install xcodegen && xcodegen && open DynSys.xcodeproj`.

## Releasing

Releases are built by GitHub Actions ([`.github/workflows/release.yml`](.github/workflows/release.yml)):

1. Bump `CFBundleShortVersionString` in [`Packaging/Info.plist`](Packaging/Info.plist) and commit.
2. Tag the same version and push the tag:
   ```sh
   git tag v0.8.0
   git push origin v0.8.0
   ```
3. The workflow builds the universal DMG on macOS and publishes a GitHub Release with it attached
   and auto-generated release notes.

You can also run the workflow by hand from the Actions tab: the DMG is then kept as a build
artifact instead of a release.

Builds are ad-hoc signed, not notarized (no paid Apple Developer account), which is why users see
the Gatekeeper prompt described under [Download](#download). With a Developer ID, add `codesign`
with that identity plus `xcrun notarytool` and `xcrun stapler` to the workflow to remove it.

## Setup notes

**Coding agents.** DynSys listens on `127.0.0.1:47823` (loopback only).
- Claude Code (terminal, IDE and the Claude Desktop app): Settings › Coding agents › Install hooks.
  Merges into `~/.claude/settings.json`, keeping a backup at `settings.json.dynsys-backup`.
- Codex: Settings › Copy config line, paste at the top level of `~/.codex/config.toml`.

**Android notifications.** Opt-in. Turn it on in Settings › Android notifications to get a URL and
token, then from MacroDroid/Tasker send `POST http://<mac-ip>:47824/notify` with
`Authorization: Bearer <token>` and `{"app": "...", "title": "...", "text": "..."}` on
"notification received". Phone and Mac must share the network.

**Focus toggle.** macOS has no public Focus API: create a Shortcut named `DynSys Focus` that
toggles the Focus you want.

## Project layout

```
DynSys/
  App/        entry point, menu bar, onboarding
  Island/     panel, geometry, motion, views and panels
  Features/   stores: timer, clipboard, shelf, agents, calendar, weather, downloads, notifications…
  Media/      Now Playing, MediaRemote stream, lyrics
  HUD/        volume/brightness key tap and system controls
  Settings/   preferences + settings window
Packaging/    Info.plist and entitlements for build.sh
scripts/      MediaRemote adapter vendoring
```

## Credits

- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg
  (BSD-3-Clause) for Now Playing on macOS 15.4+
- [LRCLIB](https://lrclib.net) for lyrics, [Open-Meteo](https://open-meteo.com) for weather,
  [ExchangeRate-API](https://www.exchangerate-api.com) for currency rates

## License

[GPL-3.0](LICENSE). Free to use, change and share; derivatives must stay open source under the
same license.
