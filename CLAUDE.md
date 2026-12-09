# Gloaming

A hobby macOS menu bar app (Swift 6, SwiftUI, macOS 14+). It keeps the Mac awake and unlocked for AI agents working unattended, and dims then blackens the screen when the owner is idle, restoring it on real input. Free, MIT, no guaranteed support (GitHub Issues, best-endeavours), distributed only as a notarised DMG on GitHub Releases (never the App Store, so private APIs are fine). Maintained by agents: keep it small and free of dependencies apart from Sparkle (updates).

## Architecture

- `Core/` is a Swift package, tested with `swift test` (`DimCoreTests` with fakes; `DimSystemTests` against the real system, read-only):
  - `DimCore` is pure logic behind protocols (`Clock`, `IdleSource`, `DisplayControlling`, `RestoreJournal`, `EventLog`). `DimEngine` is the idle/dim state machine; `Appearance` and `DisplayTarget` map idle time to backlight and gamma values; `FileJournal` persists the pre-dim brightness; `WatchdogPolicy` and `HangDetector` hold the watchdog's decisions.
  - `DimSystem` holds the macOS implementations: `SystemDisplays` (DisplayServices backlight plus gamma tables), `SystemIdleSource`, `HardwareInputMonitor` (listen-only event tap), `KeepAwake` (IOPM assertions) and `UnifiedLog`.
- `App/` is the menu bar app. `AppController` owns the engine, the tick loop, settings (JSON in UserDefaults `settings.v1`), signals, sleep/wake and display-change observers, and launch at login (SMAppService). `MenuContent` is the whole UI, a native `MenuBarExtra` menu. `LSUIElement` means no Dock icon.
- `Watchdog/` is `gloaming-watchdog`, a command-line helper embedded in `Contents/MacOS`. The app starts it with a pipe on its stdin, sends a heartbeat byte about once a second, sends `Q` before a clean quit, and the pipe hits EOF if the app dies. If the app dies while dimmed, the watchdog restores the backlight from the journal and relaunches the app (at most 3 times in 10 minutes). If the app hangs (no heartbeat for 4 s while dimmed), it restores the backlight, kills the app and relaunches it.
- `project.yml` is the XcodeGen spec. `Gloaming.xcodeproj` is generated from it: never edit the project by hand; run `xcodegen generate`.

## How dimming works (and the burn-in invariants)

- Stage 1 (after `dimDelay` idle): fade the backlight to `dimLevel`, never brightening a screen that's already dimmer. Stage 2 (after a further `blackDelay`): backlight to 0, and gamma faded to 0 too, because a backlight at 0 can still glow. Displays without a controllable backlight (external monitors, or no DisplayServices) are dimmed by gamma alone.
- Brightness is captured and journalled *before* the first change, and restored exactly on input, pause, disable, sleep, display change, quit, SIGTERM/SIGINT/SIGHUP, and at the next launch if the journal survived a crash.
- While dimmed, targets are re-applied every 2 s so auto-brightness can't creep back. Ticks run at 30 Hz while fading, 10 Hz while dimmed (fast wake) and 1 Hz otherwise.
- Gamma changes revert automatically when the process dies (WindowServer does this), so only the backlight needs the journal and watchdog.
- Neither the backlight nor gamma affects screenshots: `screencapture` and agents see the real screen while it's black. The functional test checks this.
- Nothing ever draws over the screen. No overlay windows, ever.

## Private API caveats

- DisplayServices (`/System/Library/PrivateFrameworks/DisplayServices.framework`) is loaded with `dlopen`/`dlsym` (`DisplayServicesGetBrightness`/`SetBrightness`). If it's missing or a call fails, `SystemDisplays` returns nil/false, and the engine falls back to gamma for that display and logs it. Never link it directly and never crash on it.
- It's the same API Control Centre's brightness slider uses. A macOS update could rename or remove it; check with the spike in `Tests/Functional/probe.swift` (`probe brightness`, `probe set 0.5`).

## Agent input

Polling `.hidSystemState` can't tell an agent's posted events from real input (measured: `notes/agent-input.md`). "Stay Dark While Agents Work" uses a listen-only event tap and treats only events with `eventSourceUnixProcessID == 0` as real. It needs Input Monitoring permission; without it Gloaming falls back to `.combinedSessionState`, where any input wakes the screen (the safe direction).

## Build, test, release

```bash
xcodegen generate
(cd Core && swift test --scratch-path ../scratch/core-build)      # unit tests
xcodebuild -project Gloaming.xcodeproj -scheme Gloaming -configuration Debug -derivedDataPath scratch/DerivedData build
Tests/Functional/functional-test.sh                               # end to end on the real display; leave the Mac idle
```

- The functional test changes brightness, kills and hangs the app, and restores the app's preferences afterwards. Run it before each release, along with `notes/manual-test-checklist.md`.
- Versions are year.month.n (`MARKETING_VERSION` in `project.yml`, the same scheme as Spectra Space). The build number is UTC `yyyymmddHHMM`, set by `release.sh` (never the commit count: it can shrink, and Sparkle compares it; releases up to 2026.12.3 used it, so the jump is upwards).
- To release: bump the version, merge to `main`, then run `scripts/release.sh "What changed"` from an up-to-date `main`. It runs the unit tests, archives, exports with Developer ID, notarises and staples the app, builds the DMG, then signs, notarises and staples that, checks Gatekeeper, and creates the GitHub release with `Gloaming.dmg`. Links use `releases/latest/download/Gloaming.dmg`. `scripts/release.sh --build-only` does everything except publish.
- Notarisation uses the App Store Connect API key `private_keys/AuthKey_H4THVVDRTA.p8` (git-ignored, copied from Spectra Space). Signing uses "Developer ID Application: William Warby (57KPKGV2SY)" from the login Keychain. Never commit keys.
- Automatic updates use Sparkle 2 (the one dependency; Spectra Space's updater pattern): `SUFeedURL` is `releases/latest/download/appcast.xml`, and `release.sh` signs the stapled DMG with `sign_update --account gloaming` and uploads `appcast.xml` beside it. The EdDSA private key is in the login Keychain (Sparkle's `generate_keys --account gloaming`); the public key is `SUPublicEDKey` in `project.yml`. Losing the private key means installed copies can never update again, so William keeps a backup (`generate_keys --account gloaming -x <file>` exports it). Sparkle's quit-to-install path goes through `applicationWillTerminate`, so brightness is restored and the watchdog sees a clean quit.
- The DMG window is styled like Spectra Space's: `scripts/make-dmg.sh` lays out a 660x400 window (Gloaming at 180,200, Applications at 480,200, 128-pt icons, no toolbar, sidebar, path bar or status bar) over `Packaging/dmg-background.tiff`, which `swift scripts/make-dmg-background.swift` renders at 1x and 2x. Finder writes the layout, so it needs a logged-in session and Automation permission for Finder. It builds under a unique volume name and renames it to Gloaming at the end, so a Gloaming disk that's already open can't confuse Finder. Finder draws icon labels in black on a background picture, so keep the band behind them light.
- Everything builds locally. No GitHub Actions.
- `scripts/install.sh scratch/release/Gloaming.dmg` installs into /Applications (the old copy goes to the Trash) and launches it.

## Disk hygiene

- All output lives under `scratch/` (git-ignored): `DerivedData` (xcodebuild), `core-build` (swift), `release`, `functional`. Never make another build folder.
- `scripts/clean.sh` is a dry run; `--apply` deletes the regenerable items; `--deep` also deletes the build folders. Run `scripts/clean.sh --apply` at the end of any task that built or tested.
- Before a release or a long test run, check `df -h /System/Volumes/Data`; under 30 GB free, stop and say so.

## Logs

`log stream --info --predicate 'subsystem == "com.wwarby.gloaming"'` shows the app (`app`) and watchdog (`watchdog`) categories: every capture, restore, fallback and relaunch is logged.
