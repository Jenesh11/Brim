<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Brim icon">
</p>

<h1 align="center">Brim</h1>

<p align="center">
  <b>Your MacBook's notch, filled to the brim.</b><br>
  A free, open-source notch utility for macOS — music, timers, a file shelf, clipboard history,<br>
  quick toggles, live system stats and a lock-screen widget, all in one smooth, springy island.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-black">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-orange">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue">
  <a href="https://github.com/Jenesh11/Brim/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Jenesh11/Brim?label=download&color=ff5f7a"></a>
</p>

<p align="center">
  <a href="https://github.com/Jenesh11/Brim/releases/latest"><b>⬇︎ Download Brim for macOS</b></a> — free, for Apple silicon and Intel, macOS 14 or later
</p>

<p align="center">
  <a href="#watch-the-tour"><img src="docs/media/brim-preview.gif" width="760" alt="Brim in action: the mini player, the calculator, Liquid Glass"></a><br>
  <a href="#watch-the-tour"><b>▶ Watch the 90-second tour (with sound)</b></a>
</p>

> **Status:** 1.0 — twenty-one tabs, live activities, Liquid Glass, an album-art lock screen and a
> keep-awake coffee cup. See the [changelog](CHANGELOG.md) and the
> [feature map](docs/FEATURE_MAP.md) for what's next.

## Watch the tour

https://github.com/user-attachments/assets/0bc9a5ca-b85b-43f4-977c-b00d0706f843

A full-quality copy is in [`docs/media/brim-demo.mp4`](docs/media/brim-demo.mp4).

## Screenshots

| | |
| --- | --- |
| ![Home](docs/media/home.png) **Home** — music, weather, camera and your Mac at a glance | ![Now Playing](docs/media/now-playing.png) **Now Playing** — artwork, scrubbing, synced lyrics |
| ![Liquid Glass](docs/media/liquid-glass.png) **Liquid Glass** — or classic black | ![Calculator](docs/media/calculator.png) **Calculator** — percentages, units and currencies |
| ![Translate](docs/media/translate.png) **Translate** — instant, online or on-device | ![Emoji](docs/media/emoji.png) **Emoji** — typed right where you're writing |
| ![Teleprompter](docs/media/teleprompter.png) **Teleprompter** — read under the camera | ![Terminal](docs/media/terminal.png) **Terminal** — a real shell in the notch |
| ![To-Do](docs/media/todo.png) **To-Do** — a list that lives in the notch | ![All tabs](docs/media/all-tabs.png) **Twenty-one tabs** — pin the ones you love |

<p align="center">
  <img src="docs/media/lock-screen.png" width="760" alt="The lock screen: album-art wallpaper with glass Now Playing and Battery cards"><br>
  <b>The lock screen</b> — the album art becomes your wallpaper, with glass Now Playing and Battery cards.
</p>

---

## Features

### The notch
- **Black or Liquid Glass.** Choose a solid black notch, Liquid Glass that picks up the colours
  behind it, or clear glass — with a tint for legibility and an optional rim of light.
- **Hover to peek, click to open.** The notch swells under the pointer. While music plays it
  springs into a **mini player** (artwork, scrubber, transport, output); otherwise, or on click,
  it opens the full panel. Move away and it folds back.
- **One continuous animated shape.** Size, corner radii and content animate together on tuned
  springs. Four motion profiles: Snappy, **Calm** (default), Bouncy and Gentle, plus a speed
  slider. Respects *Reduce Motion*.
- **Trackpad gestures.** Swipe down on the notch to open, swipe up on the header to close, swipe
  left/right on the header to change tabs.
- **Pin** the notch open from the header. **Haptic** ticks on Force Touch trackpads.
- **⌘1–⌘9** switch tabs and **Esc** closes, once you've clicked into the notch.
- **A coffee cup in the menu bar.** Click it to keep your Mac and its display awake (it steams
  while it does); right-click for timed sessions, the notch, clipboard, shelf and settings.
- Works on Macs **without a notch** too: an invisible hot zone at the top centre reveals a pill.

### Tabs
| Tab | What it does |
| --- | --- |
| **Home** | Cards you choose and order: Now Playing, Weather, Camera mirror, Up Next (with one-click Join for Zoom/Meet/Teams), Battery & System, Timer |
| **Now Playing** | **Synced lyrics** that follow the song (click a line to jump), scrubbing, transport, shuffle/repeat, Apple Music favourite, output device picker, volume. Works with Music, Spotify, browsers — anything that reports to macOS Now Playing |
| **Timer** | Countdown presets, custom length, stopwatch and Pomodoro focus sessions with automatic breaks |
| **Shelf** | Drop files (or text, links, images) on the notch and drag them out later. Survives restarts, follows moved files, AirDrop in one click |
| **Clipboard** | Private, on-device history of text, links, colours, images and files. Search, filter, pin. Password managers are ignored |
| **Calendar · Reminders · To-Do · Notes** | A month grid with today's agenda; reminders and events from a line like "lunch tomorrow 1pm @Work"; a private to-do list; notes saved to Apple Notes |
| **Focus** | Switch Focus modes with one click (through a shortcut you make once) and start a 25-minute focus session |
| **Calculator · Emoji · Quick Search · Translate · Launcher** | Natural maths, percentages, units and currencies; every emoji by name, typed straight into the app you're writing in; ten search engines with ⌘1–9; instant online translation or private on-device translation; pinned apps |
| **Terminal** | A real shell on a pseudo-terminal under the notch, with colours, history and ⌃C |
| **Teleprompter** | Scripts scroll right under the camera at your pace — or only while you speak — and stay hidden from screen sharing |
| **AI Usage** | Claude Code and Codex tokens, an API-price estimate, a 30-day forecast and your streak, from local logs |
| **Apps & Updates · Notifications** | Updates from apps' own Sparkle feeds, installed apps, a cache cleaner; your recent notifications |
| **Quick Settings** | Notch switches (Peek on Hover, Expand on Hover, Auto Collapse, Pin, Now Playing, Synced Lyrics, Haptics, Volume HUD) and Mac switches (Caffeine, mute sound/mic, Dark Mode, screenshot, colour picker, clipboard, lock, display off) |

### Header
- A labelled tab pill, a Shelf badge, and a menu of every tab (with ⌘ shortcuts and *Edit Tabs…*).
- **Battery** — hover for device name, health, cycle count, temperature, adapter and time left.
- **Stats** — CPU, CPU temperature, GPU, memory, every mounted disk, network up/down and the top
  processes by CPU or memory.
- Microphone mute, speaker mute (rest on it for a volume slider and output picker), **pin** and
  **lock** (press and hold to turn the display off).
- **⋯ Tools** — Identify Song, stopwatch, Pomodoro, Capture Screenshot, Capture Element (a window),
  **Capture Text** (on-device OCR, copied to the clipboard), Record Whole Screen, Record Area, Pick a
  Color, **Camera Guard**, **Clean Keyboard** and **Clean Screen**.

### Live activities on the closed notch
- Album art and an equaliser while music plays, tinted with the artwork's colour
- A banner with the new title when the song changes
- Time left on a running timer or focus session
- Volume HUD, charging / unplugged, low battery and fully charged notices
- Screen recording in progress (with Stop), keyboard cleaning countdown
- Unlock animation, Camera Guard alerts, song-identification and capture results
- **Notifications from every app** — WhatsApp, Discord, Messages, Mail, anything — the moment they
  arrive: the app's icon and name beside the camera, the message on two lines below. Click to open
  the conversation. They follow your Focus, like macOS's own banners.
- Brim's own news: an update on the way, and what changed once it's installed
- A multilingual hello when Brim starts

### Lock screen
When you lock your Mac, Brim keeps a notch pill on the lock screen with a lock icon and your battery.
While music plays, the **album art becomes the lock-screen wallpaper** (under the system clock and
password field), with **Liquid Glass Now Playing and Battery cards** in the middle: artwork, progress,
shuffle, playback and repeat controls, and optionally the current lyric. Your own wallpaper comes back
the moment you unlock. When you unlock, the lock springs
open in the notch before handing back to your desktop.

### Everything is configurable
A searchable Settings window with seventeen pages — General (with a *Suggestions* list of any
permissions a feature still needs), Appearance, Behavior, Popups, Tools, Tabs, Home, Lock Screen,
Gestures & Keys, Now Playing, Weather & Calendar, System Stats, Timer, Shelf, Clipboard, Quick
Settings and About. Global shortcuts: **⌃⌥N** toggles the notch, **⌃⌥V** opens clipboard history.

### Private when you share your screen
The notch stays out of screen sharing, recordings and screenshots — Zoom, Meet, Discord, FaceTime,
QuickTime — so only you see your music, messages and notifications. Turn on **Show Brim when sharing
your screen** in Settings › General when you want people to see it.

### Updates itself
Brim checks its GitHub releases every few hours, downloads a new version in the background, checks
it against the release's checksum and Brim's signature, and installs it when you step away for a
minute (or when it quits), then reopens. Nothing to click, and every permission you gave Brim stays
given. Settings › About has **Check Now** and the switches to turn it off.

---

## Install

1. Download **Brim-x.y.z.dmg** from the [latest release](https://github.com/Jenesh11/Brim/releases/latest),
   open it and drag **Brim** to **Applications**.
2. Open Brim. It isn't notarized by Apple yet, so the first time macOS says it can't verify it:
   open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to
   Brim. (Or run `xattr -dr com.apple.quarantine /Applications/Brim.app` in Terminal.)
3. Hover the notch to start. Turn on **Open Brim at login** in Settings › General to keep it around.

After that, Brim keeps itself up to date. (Coming from 1.0.0? It can't update itself, so download
1.1.0 once by hand.)

## Build from source

Requirements: **macOS 14 Sonoma or later** and **Xcode 16 or later** (Swift 6 toolchain).

```bash
git clone https://github.com/Jenesh11/Brim.git
cd Brim
./Scripts/setup-signing.sh   # once: a local signing identity, so macOS remembers permissions
make run        # builds dist/Brim.app, signs it, and launches it
```

Without `setup-signing.sh`, builds are signed ad hoc, and macOS treats each rebuild as a new app:
Screen Recording, Accessibility and Full Disk Access have to be given again every time.

Other targets:

```bash
make test       # unit tests (Swift Testing)
make app        # build dist/Brim.app without launching
make dmg        # package a disk image
make icon       # regenerate the app icon from Scripts/make-icon.swift
```

To keep it, drag `dist/Brim.app` to `/Applications` and turn on **Open Brim at login** in Settings.
Opening `Package.swift` in Xcode works for editing and debugging; `make app` produces the bundle
with its Info.plist, icon and media bridge.

### Permissions
Brim asks only when you use a feature that needs it:

| Permission | Used for |
| --- | --- |
| Automation (Music, Spotify, System Events) | Fallback music control, Apple Music favourites, the Dark Mode switch |
| Microphone | Only while identifying a song |
| Calendars | Up Next on Home (read-only) |
| Location | Weather for where you are (or type a city instead) |
| Camera | The camera mirror card, only while it's on |
| Screen Recording | Capture Text, screenshots and screen recording |
| Accessibility | Live notifications from every app, typing emoji into other apps, Clean Keyboard |
| Full Disk Access (optional) | Notification history from before Brim started |

Settings › General lists anything still missing, each with an **Allow** button. macOS ties Screen
Recording, Accessibility and Full Disk Access to an app's signature, so a grant made for an older
build can look switched on in System Settings while doing nothing. **Allow** clears Brim's stale
entry first, asks again, and waits for you to switch it on; Screen Recording then offers **Relaunch
Brim**, since macOS hands it over only at launch. Releases are all signed with the same identity,
so permissions survive updates. Run
`Brim.app/Contents/MacOS/Brim --diagnostics` to print what Brim can read on your Mac.

---

## How it works

```
Sources/
  BrimCore/          Pure logic, fully unit-tested: timer engine, clipboard history,
                     media model, notch geometry, system maths, formatting
  Brim/
    App/             Entry point and AppEnvironment (owns services, wires events)
    Notch/           NotchModel (state machine), ActivityCenter (live activities),
                     NotchWindowController (hover, gestures, drags), views
    Features/        NowPlaying, Home, Timer, Shelf, Clipboard, QuickSettings,
                     LockScreen, System (audio, battery, stats, caffeine, …)
    Design/          Motion springs, NotchShape, shared components
    SettingsUI/      The Settings window
Bridge/              The media bridge helper (Objective-C + perl loader)
Scripts/             build-app.sh, make-dmg.sh, make-icon.swift
```

- **The notch window** is a non-activating, transparent panel above the menu bar, sized once for
  the open state. SwiftUI animates the shape inside it, which is far smoother than resizing a
  window every frame. The panel ignores the mouse except when the pointer is over the notch, so
  clicks fall through to the menu bar.
- **Now Playing.** Since macOS 15.4, the system Now Playing API only answers Apple-entitled
  processes. Brim runs a tiny library inside Apple's own `/usr/bin/perl` (which is entitled) and
  streams JSON over a pipe — see [`Bridge/BrimMediaBridge.m`](Bridge/BrimMediaBridge.m). If that
  ever stops working, Brim falls back to controlling Music and Spotify directly over Apple Events.
- **The lock screen** widgets live in a window-server space with an absolute level above the lock
  screen, created through the private SkyLight framework at runtime. If Apple changes that API,
  the feature turns itself off rather than crashing.
- **Energy.** No per-frame polling: the timer schedules one fire date, battery uses IOKit
  notifications, audio uses CoreAudio listeners, stats sample only while visible, and animated
  views pause their timelines when idle.

Brim uses a few private macOS APIs (MediaRemote via the bridge, SkyLight, `SACLockScreenImmediate`),
so it can't ship on the Mac App Store. It's distributed as a signed app instead.

---

## Privacy
Everything stays on your Mac. Brim has **no analytics and no accounts**. It talks to the network
only for features you can see and turn off:

- **Synced lyrics** — the song's title, artist, album and length go to [LRCLIB](https://lrclib.net)
  while lyrics are on screen; results are cached locally.
- **Weather** — your location, rounded to about a kilometre (or the city you typed), goes to
  [Open-Meteo](https://open-meteo.com) once you've set a location.
- Spotify artwork, in the fallback media path.
- **Updates** — every few hours Brim asks GitHub's API for the latest release (no identifiers
  besides Brim's version in the user agent), and downloads it from GitHub when there's a new one.
  Turn it off in Settings › About.

Notifications are read from the banners macOS shows and from macOS's own notification store, on
your Mac only. Nothing about them is sent anywhere.

Clipboard history skips content that apps mark as concealed or transient — which is what password
managers do — and anything copied in apps you exclude.

## The demo video

The tour above is recorded by Brim itself: `Brim --demo tour.mov` plays a scripted walk through the
features over a clean backdrop, with sample data, and records it with macOS's own `screencapture`.
The music, **"Afterglow"**, is an original instrumental composed in code for this project
([`Scripts/make-demo-music.swift`](Scripts/make-demo-music.swift)) — no samples, free to reuse.
[`Scripts/make-demo-media.swift`](Scripts/make-demo-media.swift) mixes it in and cuts the
screenshots and preview GIF.

## Contributing
Contributions are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md). The [feature map](docs/FEATURE_MAP.md)
lists what's planned.

## License
[MIT](LICENSE). Brim is an independent project and isn't affiliated with Apple or with any other
notch app.
