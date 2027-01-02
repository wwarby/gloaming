<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_256x256@2x.png" width="160" alt="Gloaming icon: a crescent moon over hills at dusk">
</p>

<h1 align="center">Gloaming</h1>

<p align="center"><em>Let your Mac work in the dark.</em></p>

<p align="center">
  <a href="https://github.com/wwarby/gloaming/releases/latest/download/Gloaming.dmg"><strong>Download for Mac</strong></a>
  &nbsp;·&nbsp;
  <a href="https://gloaming.unreasonablypopular.com">Website</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/wwarby/gloaming/releases">Releases</a>
</p>

Gloaming is a free, open-source menu bar app for macOS. It keeps your Mac awake and unlocked while AI agents work on it unattended, and fades the screen to black while you're away, so it isn't lighting up an empty room or burning a static image into the panel. Touch the keyboard or trackpad and the screen comes straight back, exactly as bright as it was.

> [!WARNING]
> **Use Gloaming at your own risk. There's no warranty and no guaranteed support.** It's a tool its author built for his own use and publishes as is. You're welcome to [raise an issue](https://github.com/wwarby/gloaming/issues), but issues are handled on a best-endeavours basis, with no guarantee that any will be answered or acted on. It controls the backlight through a private Apple framework that a macOS update could break. An awake, unlocked Mac can be used by anyone who can reach it, so only run Gloaming somewhere you trust.

## Contents

- [Why it exists](#why-it-exists)
- [What it does](#what-it-does)
- [The menu](#the-menu)
- [Staying dark while agents work](#staying-dark-while-agents-work)
- [Install](#install)
- [Updates](#updates)
- [Uninstall](#uninstall)
- [How it works](#how-it-works)
- [Built not to leave you in the dark](#built-not-to-leave-you-in-the-dark)
- [Limitations](#limitations)
- [FAQ](#faq)
- [Troubleshooting](#troubleshooting)
- [Reporting a problem](#reporting-a-problem)
- [Building from source](#building-from-source)
- [Project layout](#project-layout)
- [Licence](#licence)

## Why it exists

Coding agents and computer-use agents can run for hours. Leave a Mac alone for a few minutes and macOS turns the display off, then locks the screen, and anything that works through the screen stalls: an agent that takes screenshots sees a lock screen, and one that clicks and types has nothing to click on.

The usual fix is a keep-awake tool, but that leaves a bright, static screen glowing all night. Screen savers and "black overlay" apps cover the screen with a window, which is exactly what an agent then sees in its screenshots.

Gloaming keeps the Mac awake and signed in, and turns the light down instead of covering it up. The display really does go dark, but the screen underneath is untouched, so screenshots and screen recordings still show the real desktop.

## What it does

When you stop using your Mac, Gloaming dims in two stages:

| Stage | When (default) | What happens |
| --- | --- | --- |
| Watching | while you're active | Nothing. Gloaming waits for you to go idle. |
| 1. Dim | after **2 min** idle | The built-in display fades to **10%** backlight (never brighter than it already was). |
| 2. Black | after **3 min** more | The backlight goes to zero *and* the display's colour tables fade to black, so the panel is truly dark. |
| Wake | the moment you touch the Mac | Brightness comes straight back to exactly where it was. |

The menu is translated into 57 languages besides English and follows your Mac's language.

Every delay, the dim level and the fade time can be changed from the menu, and "Then Black After" can be set to **Never** if you only want the first stage.

Meanwhile, **Keep Mac Awake** stops the display and the system from idle-sleeping, so the screen never locks and agents keep their terminals, browsers and signed-in sessions.

## The menu

Gloaming lives in the menu bar as a small moon. It has no Dock icon and no windows: everything is in that one menu.

<p align="center"><img src="docs/img/menu.png" width="439" alt="Gloaming's menu, open from the moon in the menu bar"></p>

| Item | What it does | Default |
| --- | --- | --- |
| *Status line* | Shows what's happening now: "Dims after 2 min idle", "Dimmed", "Screen black", "Paused for 1 h" or "Dimming is off". | |
| **Keep Mac Awake** | Holds power assertions so neither the display nor the system idle-sleeps, which also keeps the lock screen away. | On |
| **Dim When Idle** | Turns the dimming on or off. With it off, Gloaming only keeps the Mac awake. | On |
| **Dim After** | Idle time before stage 1: 1, 2, 5, 10, 15 or 30 minutes. | 2 min |
| **Dim To** | Backlight level for stage 1: 0%, 5%, 10%, 20%, 30% or 50%. | 10% |
| **Then Black After** | Further idle time before stage 2: Never, or 1, 2, 3, 5, 10, 15 or 30 minutes more. | 3 min more |
| **Fade** | How long each stage takes to fade in: Instant, 1, 3, 5 or 10 seconds. | 3 s |
| **Stay Dark While Agents Work** | Only real keyboard, trackpad and mouse input wakes the screen; input posted by software doesn't. See [below](#staying-dark-while-agents-work). | On |
| **Allow Input Monitoring…** | Appears only when the setting above needs a permission you haven't granted, and takes you to it. | |
| **Dim Now** | Starts dimming straight away, without waiting for the idle delay. | |
| **Pause Dimming** | Stops dimming for 15 minutes, 1 hour, 3 hours, or until you choose **Resume Dimming**. Keep Mac Awake carries on. | |
| **Launch at Login** | Starts Gloaming when you log in. | On |
| **Language** | Shows Gloaming in any of its 58 languages, or in your Mac's own (**System Default**). It's the same setting as Gloaming's entry in **System Settings › General › Language & Region**. | System Default |
| **Check for Updates…** | Checks GitHub for a newer version now. | |
| **Gloaming *version* on GitHub…** | Opens this repository. | |
| **Report an Issue…** | Opens [GitHub Issues](https://github.com/wwarby/gloaming/issues) to report a bug or ask for a feature. Issues are read on a best-endeavours basis, with no guarantee they'll be fixed. | |
| **Quit Gloaming** (⌘Q) | Restores the screen and quits. The Mac can sleep normally again. | |

Settings are saved as you change them and kept across restarts and updates.

## Staying dark while agents work

An agent driving your Mac moves the pointer, clicks and types, and to macOS that looks like someone using the computer. Without help, Gloaming would wake the screen every time an agent did anything.

With **Stay Dark While Agents Work** on, Gloaming watches input events (listen-only: it never changes, blocks or records them) and checks where each one came from. Events from real hardware wake the screen; events that software posted are ignored, so the screen stays dark while the agent works and wakes only when *you* come back. The measurements behind this are in [notes/agent-input.md](notes/agent-input.md).

This needs **Input Monitoring** permission, which Gloaming asks for on first launch. If you don't grant it, Gloaming falls back to macOS's ordinary idle timer, and any input, yours or an agent's, wakes the screen. That's the safe direction: nothing can leave you staring at a black screen.

## Install

**Requirements:** macOS 14 Sonoma or later.

1. [Download Gloaming.dmg](https://github.com/wwarby/gloaming/releases/latest/download/Gloaming.dmg) from the [latest release](https://github.com/wwarby/gloaming/releases/latest).
2. Open it and drag **Gloaming** to **Applications**.
3. Open Gloaming from Applications. It's signed with an Apple Developer ID and notarised by Apple, so Gatekeeper opens it without any warnings or workarounds.
4. A moon appears in the menu bar. On first launch Gloaming adds itself to your login items and asks for **Input Monitoring** permission (see [above](#staying-dark-while-agents-work)). Allow it in **System Settings › Privacy & Security › Input Monitoring** if you want the screen to stay dark while agents work.

**Quit it by accident?** Open it again like any other app: press ⌘ Space, type *Gloaming* and press Return, or double-click it in Applications. The moon comes back in the menu bar. It also starts by itself at login while **Launch at Login** is on.

## Updates

Gloaming updates itself with [Sparkle](https://sparkle-project.org), the same way [SpectraSpace](https://github.com/wwarby/spectra-space) does. Once a day it reads the update feed (`appcast.xml`) attached to the latest GitHub release. If there's a newer version, it downloads it in the background, checks that it's signed with Gloaming's update key, and installs it. You can check at any time with **Check for Updates…** in the menu.

The only network requests Gloaming makes are these update checks to GitHub. There are no accounts, analytics or telemetry.

Versions are numbered *year.month.n*, so 2026.12.1 is the first release of December 2026.

## Uninstall

1. Click the moon in the menu bar and choose **Quit Gloaming**. Your screen brightness comes back as it quits.
2. Drag **Gloaming** from Applications to the Bin. That also removes it from your login items; if it's still listed in **System Settings › General › Login Items**, remove it there.
3. If you allowed Input Monitoring, remove Gloaming from **System Settings › Privacy & Security › Input Monitoring**.
4. Optional: delete its leftover settings at `~/Library/Preferences/com.wwarby.gloaming.plist`, `~/Library/Application Support/com.wwarby.gloaming` and `~/Library/Caches/com.wwarby.gloaming`.

## How it works

- **Keeping awake.** Gloaming holds standard IOKit power assertions that stop the display and the system from idle-sleeping. Because the display never sleeps, the screen never locks. Turn off **Keep Mac Awake** or quit Gloaming and the assertions are released.
- **Backlight.** On the built-in display, brightness is set through Apple's private DisplayServices framework, the same one the brightness keys and Control Centre's slider use. It's loaded at runtime, never linked, so if a macOS update removes it Gloaming falls back to gamma rather than crashing.
- **Gamma.** For full black, and for any display without a controllable backlight, Gloaming scales the display's colour lookup tables towards zero. A panel at minimum backlight can still glow faintly; with the gamma at zero as well, it can't.
- **No overlays.** Nothing is ever drawn over the screen. Backlight and gamma are applied after the desktop is composed, so `screencapture`, screen recordings and agents that take screenshots see the real, normal-looking desktop while the panel is black.
- **Idle time** comes from macOS's own input timers, or, with Stay Dark While Agents Work on, from a listen-only event tap that counts only events from real devices.
- **Holding the dark.** While dimmed, Gloaming re-applies its levels every couple of seconds so auto-brightness can't creep the screen back up. It checks for input ten times a second while dimmed, so waking feels instant.

## Built not to leave you in the dark

The worst thing a dimmer can do is leave you with a black screen and no way to get it back. Gloaming has several layers of protection:

- **The original brightness is saved to disk before anything changes**, and restored exactly on input, on pause, when dimming is turned off, when the Mac sleeps or wakes, when you switch users, when displays are connected or disconnected, on quit, and when the app is asked to stop (SIGTERM, SIGINT, SIGHUP).
- **A watchdog** (`gloaming-watchdog`, a tiny helper inside the app bundle) keeps an eye on the app. If the app crashes or is force-quit while the screen is dimmed, the watchdog restores the brightness and relaunches it. If the app stops responding for 4 seconds while dimmed, the watchdog restores the brightness, ends the app and relaunches it. It gives up after 3 relaunches in 10 minutes, so it can never loop.
- **Gamma resets itself.** macOS reverts colour-table changes automatically when the process that made them exits, so only the backlight needs the journal and the watchdog.
- **At the next launch**, if a saved brightness is still on disk because everything else failed, Gloaming restores it before doing anything else.

These paths are covered by unit tests and by an end-to-end functional test that runs on a real display (see [Building from source](#building-from-source)).

## Limitations

- **Closing the lid** still puts a MacBook to sleep unless an external display, keyboard and power are connected (clamshell mode). Preventing that needs admin rights, and Gloaming doesn't ask for them.
- **Private API.** The backlight control uses a private Apple framework. A future macOS release could change or remove it. If it does, Gloaming falls back to gamma-only dimming, which still goes dark but may leave the backlight on.
- **External displays** dim with gamma. Once the picture is black, Gloaming puts the monitor into standby over its video cable (DDC/CI), so its light goes out too, and wakes it on input, which takes a couple of seconds. This needs an Apple silicon Mac and a monitor that reports a standby mode, with DDC/CI switched on in the monitor's own menu. Otherwise the picture goes black but the light stays on. A monitor that twice fails to wake, or disconnects in standby, is left on from then on. If one ever stays dark, press its power button.
- **Secure input.** While a password field has focus, macOS hides keystrokes from event taps, so a key press might not wake the screen. Moving the pointer or touching the trackpad always does.
- **Virtual input devices.** An agent that drives the Mac through a virtual HID device, rather than posting events, looks like real hardware and wakes the screen. None of the common tools work that way.
- **Security.** Keeping the Mac awake and unlocked is the whole point, and it also means anyone at the keyboard can use it. Only run Gloaming somewhere you trust.

## FAQ

**Is this a screen saver?** No. A screen saver draws over the screen, and the lock screen follows it. Gloaming draws nothing; it turns the light down.

**Will my agents' screenshots be black?** No. Screenshots and screen recordings capture the desktop before the backlight and gamma are applied, so they look completely normal.

**Does it save power?** Some: the backlight is one of the biggest power draws on a laptop, and it's off. The Mac itself stays awake, because that's what the agents need.

**Does it work on desktop Macs?** Yes. Displays without a built-in, controllable backlight are dimmed with gamma, then put into standby if they support it.

**Can I use it just to keep the Mac awake?** Yes. Turn off **Dim When Idle** and leave **Keep Mac Awake** on.

**Can I use it just to dim, and let the Mac sleep as usual?** Yes. Turn off **Keep Mac Awake**. Bear in mind the screen will then lock when macOS decides to sleep the display.

**Why is it called Gloaming?** Gloaming is an old Scots word for twilight: the light that's left after the sun goes down.

**Where do I report a bug or ask for a feature?** On [GitHub Issues](https://github.com/wwarby/gloaming/issues). See [Reporting a problem](#reporting-a-problem).

## Troubleshooting

- **The screen stays dark after I come back.** Move the pointer or touch the trackpad; a key press can be missed while a password field has focus. If the app has hung, the watchdog restores the screen within about 4 seconds and relaunches Gloaming.
- **Agents keep waking the screen.** Check that **Stay Dark While Agents Work** is on and that Gloaming is allowed in **System Settings › Privacy & Security › Input Monitoring**. If **Allow Input Monitoring…** shows in the menu, the permission is missing.
- **The Mac still locks.** Check that **Keep Mac Awake** is on and Gloaming is running (the moon is in the menu bar). Closing the lid will still sleep a MacBook.
- **Logs.** Every capture, restore, fallback and relaunch is logged. To watch them live:

  ```bash
  log stream --info --predicate 'subsystem == "com.wwarby.gloaming"'
  ```

## Reporting a problem

There's no formal support, but you can [raise an issue on GitHub](https://github.com/wwarby/gloaming/issues) for a bug, a question or a feature request. Issues are looked at on a best-endeavours basis: there's no guarantee that any will be answered, fixed or acted on, and no timescale. Pull requests are welcome on the same terms.

A good report says which version of Gloaming and macOS you're on, what you expected, what happened instead, and includes any relevant lines from the log (see [Troubleshooting](#troubleshooting)). You need a GitHub account, and issues are public.

## Building from source

You need Xcode (Swift 6) and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Sparkle is the only dependency and Xcode fetches it through Swift Package Manager.

```bash
brew install xcodegen
xcodegen generate                       # creates Gloaming.xcodeproj from project.yml

# unit tests
(cd Core && swift test --scratch-path ../scratch/core-build)

# debug build
xcodebuild -project Gloaming.xcodeproj -scheme Gloaming -configuration Debug \
  -derivedDataPath scratch/DerivedData build

# end-to-end test on the real display (changes brightness; leave the Mac alone while it runs)
Tests/Functional/functional-test.sh
```

### Translations

The app's text is in `App/Localizable.xcstrings`, keyed by the English; the website's is in `docs/_data/i18n/<language>.json`. New text goes into every language in the same change. `scripts/check-translations.py` lists anything missing.

All build output goes under `scratch/`, which git ignores. `scripts/clean.sh` lists what it would delete and `scripts/clean.sh --apply` deletes it.

### Releasing

Releases are built, signed and notarised locally; there's no CI. Bump `MARKETING_VERSION` in `project.yml`, merge to `main`, then from an up-to-date `main`:

```bash
scripts/release.sh "What changed"
```

It runs the unit tests, archives the app, signs it with the Developer ID certificate, has Apple notarise and staple the app and the DMG, checks Gatekeeper, signs the DMG for Sparkle, writes `appcast.xml`, and creates the GitHub release with `Gloaming.dmg` and `appcast.xml`. `scripts/release.sh --build-only` does everything except publish.

## Project layout

| Path | What's there |
| --- | --- |
| `App/` | The menu bar app (SwiftUI `MenuBarExtra`): settings, the tick loop, sleep, wake and display observers, launch at login and updates. |
| `Core/Sources/DimCore/` | Pure logic, fully unit-tested: the idle and dimming state machine, brightness maths, settings, the restore journal and the watchdog's decisions. |
| `Core/Sources/DimSystem/` | The macOS side: DisplayServices backlight, gamma tables, monitor standby over DDC/CI, idle timers, the input monitor, power assertions and logging. |
| `Watchdog/` | `gloaming-watchdog`, the helper that restores the screen and relaunches the app if it dies or hangs. |
| `Tests/Functional/` | The end-to-end test and a small probe tool for the display APIs. |
| `notes/` | Measurements and the manual test checklist. |
| `scripts/` | Release, install, clean and icon scripts. |
| `docs/` | The website, [gloaming.unreasonablypopular.com](https://gloaming.unreasonablypopular.com), built with Jekyll and served by Cloudflare (`cloudflare/`) on every push to `main`. `_data/i18n/` holds its text, one file per language. |
| `project.yml` | The XcodeGen project spec. |

## Licence

[MIT](LICENSE) © William Warby. Gloaming uses [Sparkle](https://sparkle-project.org) (MIT) for updates.

The software is provided as is, without warranty of any kind, and the author is not liable for any damage or loss arising from its use. In plain English: you use Gloaming entirely at your own risk, and any help is on a best-endeavours basis only.
