# Changelog

Each version's section here becomes its release notes on GitHub.

## 1.1.1 — 2026-11-30

- The first release signed with Brim's own signing identity. From here on, macOS keeps Screen
  Recording, Accessibility and Full Disk Access through every update, and Brim only installs
  updates signed the same way.
- Settings › About says when Brim last checked for updates in words ("3 minutes ago").

## 1.1.0 — 2026-11-30

Notifications from every app, a microphone mute that holds, privacy when you share your screen,
and updates that install themselves.

### Notifications from every app
- WhatsApp, Discord, Messages, Mail, Slack — every app's notifications now appear on the notch the
  moment they arrive. Brim reads the banners macOS shows (with Accessibility), so it works without
  Full Disk Access and follows your Focus the way macOS's banners do.
- A new design: the app's icon and name either side of the camera, the sender in bold and the
  message on two lines below. Click it to open the conversation itself.
- The Notifications tab keeps them, and Full Disk Access (optional) adds history from before Brim
  started.

### Permissions that stick
- Clicking **Allow** for Screen Recording, Accessibility or Full Disk Access now works even when
  System Settings already shows Brim switched on: Brim clears the stale entry left by an older
  build, asks again, and watches until you switch it on. Screen Recording then offers
  **Relaunch Brim**, because macOS only hands it over at launch.
- Releases are now signed with one stable identity, so macOS keeps Brim's permissions through
  every update. (One last time after installing 1.1.0: allow Screen Recording and Accessibility
  in Settings › General.)

### Microphone mute that really mutes
- The mic button in the notch and Quick Settings now mutes every microphone — built-in, headset,
  USB — not just the default one, so Discord, Zoom, Meet and FaceTime hear nothing whichever mic
  they use.
- While muted, Brim puts the mute back if an app turns the input volume up again, and mutes
  microphones you plug in. The mute survives Brim restarting; unmuting restores each mic's volume.

### Private when you share your screen
- The notch, its popovers and the lock-screen widgets are now left out of screen sharing,
  recordings and screenshots by default. Turn on **Show Brim when sharing your screen** in
  Settings › General to let people see it.

### Automatic updates
- Brim checks its GitHub releases every few hours, downloads a new version in the background,
  verifies its checksum and signature, and installs it when you step away for a minute or when it
  quits, then reopens — no clicks. The notch tells you when an update is on the way and what
  changed afterwards. **Check Now**, release notes and the switches are in Settings › About, and
  **Check for Updates…** is in the menu bar menu.

## 1.0.0 — 2026-11-30

The first public release: your MacBook's notch, filled to the brim.

### The notch
- Hover to peek at a mini player, click to open the full panel; springy animations with four
  motion profiles, trackpad swipes, ⌘1–⌘9 tab shortcuts and a pin to keep it open.
- **Black, Liquid Glass or clear glass**, with a tint for legibility and a rim of light.
- Works on Macs without a notch too, as a pill at the top of the screen.

### Twenty-one tabs
- **Home**, **Now Playing** (synced lyrics, output picker, favourites), **Timer** (countdown,
  stopwatch, Pomodoro), **Shelf**, **Clipboard** and **Quick Settings**.
- **Calendar** with a month grid and natural-language quick add ("lunch tomorrow 1pm @Work"),
  **Reminders**, **To-Do**, **Notes** (saved to Apple Notes) and **Focus** modes.
- **Calculator** (percentages, functions, units and live currency rates), **Emoji** (typed straight
  into the app you're using), **Quick Search** with ten engines, **Translate** (instant online, or
  private on-device) and a **Launcher** for your apps.
- **Terminal** — a real shell with colours and history — a **Teleprompter** that scrolls under the
  camera and can follow your voice, **AI Usage** for Claude Code and Codex, **Apps & Updates** with
  a cache cleaner, and **Notifications**.
- Pin your favourites to the tab bar; everything else is one click away in the tab grid.

### Live activities on the closed notch
- Album art and an equaliser while music plays, track changes, timers, volume, charging and
  battery notices, screen recording, Camera Guard alerts and mirrored notifications.

### Lock screen
- While music plays, the album art becomes the lock-screen wallpaper, with Liquid Glass
  Now Playing and Battery cards under the clock. Your own wallpaper comes back when you unlock.

### Menu bar
- A coffee cup: click to keep your Mac and display awake, right-click for timed sessions and the
  rest of Brim.

### Under the hood
- Native Swift and SwiftUI, a universal app for Apple silicon and Intel, macOS 14 or later.
- Everything stays on your Mac, except what you ask for online: weather, lyrics, exchange rates and
  online translation.
