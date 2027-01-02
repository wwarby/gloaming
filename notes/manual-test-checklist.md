# Manual test checklist

Run before each release, on the installed build in /Applications. Most of
it is automated by `Tests/Functional/functional-test.sh` (run that first, and
leave the Mac alone while it runs); the items marked (manual) need a person.

Use short timings while testing: Dim After 1 min, Then Black After 1 min
more, Fade 3 s.

## Keep awake
- [ ] Menu shows "Keep Mac Awake" ticked; `pmset -g assertions` lists
      `PreventUserIdleDisplaySleep` and `PreventUserIdleSystemSleep` named
      "Gloaming keeps the Mac awake for unattended work".
- [ ] Leave the Mac longer than its "Turn display off" setting: the display
      never sleeps and the lock screen never appears. (manual)
- [ ] Untick it: the assertions disappear.

## Dimming
- [ ] After the dim delay the built-in screen fades to the dim level, then to
      black after the further delay.
- [ ] **While black, run `screencapture -x /tmp/shot.png` (over SSH or from an
      agent) and open it: it shows the real screen contents, not black.**
- [ ] Any key or trackpad touch restores the exact brightness from before
      dimming at once.
- [ ] Set brightness by hand, let it dim and wake: your setting is restored,
      not an older one.
- [ ] Dim Now dims immediately; moving the pointer undoes it.
- [ ] Pause Dimming › For 15 Minutes: no dimming; menu says "Paused for …";
      Resume Dimming works.
- [ ] External display (if available): dims by gamma, goes black, its light goes
      out within about 25 s, and input brings it back within a few seconds. (manual)
- [ ] Wake it within 5 s of going black: it stays on for the next minute. (manual)
- [ ] Quit, and separately `kill -9`, while it's in standby: it wakes. (manual)
- [ ] Connect or disconnect a display while dimmed: everything restores,
      then dims again if still idle. (manual)

## Agent input
- [ ] With "Stay Dark While Agents Work" on and Input Monitoring granted:
      while black, `scratch/functional/probe move` (a synthetic mouse nudge; the functional test builds the probe)
      leaves the screen black; touching the trackpad wakes it.
- [ ] Turn it off: `scratch/functional/probe move` wakes the screen.
- [ ] Revoke Input Monitoring and relaunch: menu shows "Allow Input
      Monitoring…"; synthetic input wakes the screen (safe fallback).

## Safety
- [ ] Quit from the menu while black: brightness restored.
- [ ] `kill -TERM` and `kill -INT` while black: brightness restored, app does
      not relaunch.
- [ ] `kill -9` while black: brightness restored within a second by the
      watchdog, app relaunches.
- [ ] `kill -STOP` while black: within ~4 s the watchdog restores, kills and
      relaunches the app.
- [ ] Simulate a crash with the watchdog gone too (`kill -9` the watchdog, then
      the app, while black), then relaunch the app: it restores the
      brightness from its journal at launch.
- [ ] Close the lid while dimmed, open it: normal brightness, dimming resumes. (manual)
- [ ] Sleep from the Apple menu while black, wake: normal brightness. (manual)
- [ ] Fast user switch / log out while dimmed: brightness restored. (manual)

## Install and launch
- [ ] Fresh DMG download opens without a Gatekeeper warning (notarized and
      stapled); drag to Applications; launches with no Dock icon.
- [ ] First launch registers Launch at Login (ticked in the menu, listed in
      System Settings › General › Login Items).
- [ ] Log out and in: Gloaming starts on its own. (manual)
- [ ] Opening a second copy quits the second copy.
- [ ] Report an Issue… opens github.com/wwarby/gloaming/issues; hovering it
      shows the best-endeavours note.

## Language

- [ ] Language › Deutsch changes the whole menu at once and is ticked;
      System Settings › General › Language & Region shows the same choice.
- [ ] Language › System Default goes back to the Mac's language.
