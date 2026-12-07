<p align="center"><img src="App/Assets.xcassets/AppIcon.appiconset/icon_256x256@2x.png" width="160" alt="Gloaming icon: a crescent moon over a dusk horizon"></p>

# Gloaming

A free, open-source macOS menu bar app that keeps your Mac awake and unlocked while AI agents work on it unattended, and fades the screen to black when you step away, so nothing burns in.

> **Use at your own risk. No support of any kind is offered.** Gloaming is built for its author's own use and published as is. It controls the backlight through a private Apple framework.

## Why

When you leave a Mac alone, the display sleeps and the screen locks, and agents that work from screenshots get stuck. Keeping the screen on fixes that, but leaves a bright, static image on screen for hours. Gloaming keeps the Mac awake and unlocked, but turns the light down:

1. After a delay you choose (1 to 30 minutes), the built-in display fades to a dim level.
2. After a further delay, it fades to fully black: backlight off, and the colour tables taken to black as well.
3. The moment you touch the keyboard or trackpad, the screen comes back at exactly the brightness it had.

Nothing is drawn over the screen. It isn't a screensaver or a lock screen, so agents can still take normal screenshots while the screen is black.

## Features

- **Keep Mac Awake** holds power assertions so the display and system never idle-sleep, which also means the lock screen never appears.
- **Two-stage dimming:** dim after *n* minutes, then black after *m* more, with the fade time and dim level adjustable from the menu.
- **Stay Dark While Agents Work:** with Input Monitoring permission, only real keyboard, trackpad and mouse input wakes the screen; input posted by agents doesn't. ([How](notes/agent-input.md))
- **External displays** dim through gamma.
- **Dim Now** and **Pause Dimming** (15 minutes, 1 hour, 3 hours, or until resumed).
- **Launch at Login**, a menu bar icon only, and no Dock icon.
- **Built not to leave you in the dark:** brightness comes back on quit, on sleep, when displays change, and on SIGTERM. A small watchdog restores it if the app crashes, is force-killed or hangs, then relaunches the app. A journal on disk restores it at the next launch if everything else failed.

## Install

[Download Gloaming.dmg](https://github.com/wwarby/gloaming/releases/latest/download/Gloaming.dmg), open it and drag Gloaming to Applications. It's signed with an Apple Developer ID and notarised, so it opens like any other app. It needs macOS 14 or later.

On first launch Gloaming adds itself to your login items and asks for **Input Monitoring** permission, which "Stay Dark While Agents Work" needs. You can decline: the screen will then wake for agent input too.

Closing the lid still puts a Mac to sleep unless an external display is connected. Gloaming doesn't change that, because preventing it needs admin rights.

## Build

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
(cd Core && swift test --scratch-path ../scratch/core-build)
xcodebuild -project Gloaming.xcodeproj -scheme Gloaming -derivedDataPath scratch/DerivedData build
```

`Tests/Functional/functional-test.sh` runs an end-to-end test on the real display. Release steps are in [CLAUDE.md](CLAUDE.md).

## Licence

MIT. See [LICENSE](LICENSE).
