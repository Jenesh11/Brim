# Feature map

Brim started from a survey of the commercial notch app *Notchy* (version 2.0.14, on macOS 27):
its settings, notch tabs, live activities and lock-screen behaviour. This page lists what that
category of app does, and where Brim stands. It describes features in general terms only. Brim's
code, design and assets are original.

Legend: ✅ in Brim today · 🟡 partly · 🗺️ planned · ➖ out of scope for now

## The notch itself
| Feature | Brim |
| --- | --- |
| Hover to peek, hover/click to open, auto-collapse with delays | ✅ |
| Spring animations with selectable "feel" (Snappy / Calm / Bouncy) and speed | ✅ (+ Gentle, Reduce Motion support) |
| Swipe gestures (open, close, switch tabs) | ✅ |
| Pin the notch open | ✅ |
| Haptic feedback | ✅ |
| Choose display, simulated pill on Macs without a notch | ✅ |
| Menu-bar coffee cup: click to keep the Mac (and display) awake, timed sessions, right-click menu | ✅ |
| Hide from screen recordings | ✅ |
| Hover mini player (Peek on Hover) | ✅ |
| Resizable open panel | 🟡 three sizes; free resizing 🗺️ |
| Tab menu with ⌘1–9 shortcuts, Esc to close | ✅ (all-tabs grid in the notch; right-click to pin to the bar) |
| Command palette (search tabs, apps, shelf, clipboard) | 🗺️ |
| Detach tabs into menu-bar popovers | 🗺️ |
| Notch material: black, Liquid Glass or clear glass, with tint and rim | ✅ (Liquid Glass on macOS 26+, frosted blur before) |
| Hide the notch / black menu bar, menu-bar icon hiding | ➖ |

## Tabs
| Tab | Brim |
| --- | --- |
| Home with chosen, reordered cards: Now Playing, Weather, Camera, Up Next, Battery, Timer | ✅ |
| Now Playing: artwork, scrubbing, transport, shuffle/repeat, volume | ✅ |
| Synced lyrics (click to seek), output switcher, Apple Music favourite | ✅ |
| Desktop/floating lyrics, per-app volume & EQ | 🗺️ |
| Timer: countdown presets, stopwatch, Pomodoro | ✅ |
| Focus stats (streaks, weekly chart), app/site blocking while focusing | 🗺️ |
| Shelf: drop, drag out, persistence, AirDrop | ✅ |
| Shelf: "shake to open" while dragging, file conversions, LocalSend | 🗺️ |
| Clipboard: history, pins, search, filters, privacy exclusions | ✅ |
| Clipboard: smart actions, OCR search, paste-on-click (needs Accessibility) | 🗺️ |
| Quick Settings switches, configurable | ✅ |
| Calendar (month grid, agenda, natural-language add) and Reminders tabs | ✅ |
| To-Do, Notes (save to Apple Notes), Focus modes (via Shortcuts), Launcher | ✅ |
| Calculator (percentages, functions, units, currencies), Emoji (types into the focused app), Quick Search, Translate (online or on-device) | ✅ |
| Teleprompter with voice pacing, hidden from screen sharing | ✅ |
| Terminal (PTY shell), AI usage (Claude Code + Codex), Apps & Updates (Sparkle feeds, cleaner), Notifications | ✅ |
| Camera mirror | ✅ (Home card) |
| Stocks | ➖ |

## Header
| Feature | Brim |
| --- | --- |
| Battery percentage, hover for health, cycles, temperature | ✅ |
| Stats: CPU, CPU temperature, GPU, memory, every disk, network, top processes | ✅ |
| Identify the song playing nearby | ✅ (ShazamKit; needs a signed build with the ShazamKit capability) |
| Microphone mute | ✅ |
| Pin and Lock (hold for display off) in the header | ✅ |
| ⋯ tools: screenshot, element, text (OCR), record screen/area, colour picker, Camera Guard, Clean Keyboard, Clean Screen, stopwatch, Pomodoro | ✅ |

## Live activities (closed notch)
| Feature | Brim |
| --- | --- |
| Now Playing art + equaliser, track-change banner | ✅ |
| Running timer | ✅ |
| Volume HUD | ✅ (shown alongside the system HUD) |
| Replace the system volume/brightness HUD | 🗺️ (needs media-key interception) |
| Charging, unplugged, low-battery, fully-charged notices | ✅ |
| Unlock animation | ✅ |
| Notifications mirror — every app, live, click to open the conversation | ✅ (Accessibility; Full Disk Access adds history) |
| Microphone mute across every input device, enforced while muted | ✅ |
| Hidden from screen sharing by default | ✅ |
| Calls and messages | 🗺️ |
| AirPods / Bluetooth connect + battery | 🗺️ |
| Downloads progress, new screenshot island | 🗺️ |
| Camera/microphone alerts (Camera Guard) | ✅ |
| Focus-mode changes, Caps Lock | 🗺️ |
| Several activities at once, ranked | 🟡 music + timer combine; general ranking 🗺️ |

## Lock screen
| Feature | Brim |
| --- | --- |
| Notch pill with lock icon and battery | ✅ |
| Now Playing card with controls | ✅ |
| Unlock animation in the pill, lock/unlock sounds | ✅ |
| Preview the lock-screen widgets without locking | ✅ |
| Album-art wallpaper while music plays, own clock, Liquid Glass player card | ✅ |
| Current lyric on the lock screen | ✅ |
| Weather, timer, calendar widgets on the lock screen | 🗺️ |

| Face-based unlock | ➖ (security-sensitive; not planned) |

## Settings
| Area | Brim |
| --- | --- |
| General: permission suggestions, login item, Hello Intro, time format, menu-bar icon, display | ✅ |
| Searchable settings sidebar | ✅ |
| Appearance: motion, speed, size, glow, tint, pill size | ✅ |
| Behavior: hover, delays, gestures, default tab | ✅ |
| Tabs: show/hide and reorder | ✅ |
| Live activities toggles | ✅ |
| Timer, Shelf, Clipboard, Quick Settings, Lock Screen panes | ✅ |
| Automatic updates from GitHub releases (checksum + signature checked) | ✅ |
| Localisation, iCloud sync of settings | 🗺️ |

## Suggested next milestones
1. **Distribution:** Developer ID signing + notarisation in CI, Homebrew cask.
2. **HUD replacement:** intercept volume/brightness keys (needs Accessibility) and hide the system HUD.
3. **Bluetooth & AirPods** activity with battery levels.
4. **Downloads and screenshots** activities.
5. **Command palette** and a customisable Home.
6. **Stocks, activity stats, Knock gestures, calls & messages** — the remaining Notchy-style
   features, each a project of its own.
