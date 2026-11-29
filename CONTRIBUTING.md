# Contributing to Brim

Thanks for helping! Brim aims to be the smoothest notch app on the Mac, so the bar is
"feels native, costs nothing when idle".

## Getting set up
```bash
make test   # unit tests
make run    # build, sign ad hoc and launch dist/Brim.app
```
Quit any other notch app while testing, or the two notches will overlap.

## Where things go
- **Pure logic goes in `BrimCore`** (Swift 6 language mode) and gets tests in `Tests/BrimCoreTests`.
  If it doesn't need AppKit, it belongs there.
- **Services** (`Features/*/…Service.swift`) are `@MainActor @Observable` classes owned by
  `AppEnvironment`. They expose state, and callbacks for events the notch should react to.
- **Views** read services from the SwiftUI environment. Keep them declarative; side effects go
  through services.
- **Motion:** use `Motion.animation(_:_:)` and the shared transitions in `Design/Motion.swift`
  instead of ad hoc `.spring(...)` values, so the motion settings apply everywhere.

## Principles
1. **Smooth.** Animate shape, size and content together. Never resize windows per frame.
2. **Idle means idle.** No polling loops. Prefer notifications and listeners; when a timer is
   unavoidable, give it a tolerance and stop it when nothing is visible.
3. **Private by default.** No analytics, no network unless a feature clearly needs it, and
   then opt-in.
4. **Fail soft.** Private APIs are looked up at runtime; if one is missing, the feature turns off
   and the rest of the app keeps working.
5. **Explain permissions.** Ask only when the user reaches for a feature that needs one.

## Pull requests
- One focused change per PR, with a short description of the why.
- `make test` passes, and the app builds with `make app` without new warnings.
- For UI changes, include a short screen recording.

## Checking the notch without a mouse

Two launch flags help when you can't hover the notch (scripts, screenshots, CI):

```bash
dist/Brim.app/Contents/MacOS/Brim --open calculator      # open and pin the notch on a tab
dist/Brim.app/Contents/MacOS/Brim --snapshot /tmp/brim   # render every tab to PNGs, then quit
dist/Brim.app/Contents/MacOS/Brim --preview-lock [cards.png]        # show the lock-screen widgets (and render them)
dist/Brim.app/Contents/MacOS/Brim --test-lock-wallpaper image.png    # swap the wallpaper in for six seconds
```

The lock-screen widgets live in a window-server space at absolute level 400, just above the
lock screen (300). `defaults write dev.brim.Brim lockSpaceLevel -int N` overrides it for testing.

Lock-screen events (lock, unlock, windows shown) are logged to
`~/Library/Application Support/Brim/lock.log`.

`BRIM_SNAPSHOT_TABS=aiUsage,terminal` limits `--snapshot` to some tabs and `BRIM_SNAPSHOT_WAIT=5`
waits longer on each. Renders are offscreen, so Liquid Glass and a few symbols don't appear in them.

## Releasing

1. Add a section for the new version at the top of `CHANGELOG.md` and put the number in `VERSION`.
2. Commit, then tag and push: `git tag v1.2.3 && git push origin main v1.2.3`.
3. The **Release** workflow tests, builds the universal app and publishes a GitHub Release with
   `Brim-1.2.3.dmg`, a zip and checksums. It can also be started from the Actions tab.
