# Can Gloaming tell agent input from real input?

Spec question: can `.hidSystemState` vs `.combinedSessionState` idle time let
the screen stay dark while an agent clicks and types, waking only for real
hardware input?

**Answer: not reliably by polling. Yes with a listen-only event tap, which
needs Input Monitoring permission.** Gloaming ships the tap as the opt-in
"Stay Dark While Agents Work" setting (on by default, so first launch asks
for the permission), and falls back to polling when permission is missing.

## Measurements (MacBook Air, Apple Silicon, macOS 27.2, 2026-12-07)

The user idle for at least 12 s first; then each synthetic event was posted
and both idle timers read 0.3 s later. "reset" means the timer dropped to
under a second.

| Synthetic event (source state → tap) | `.hidSystemState` | `.combinedSessionState` | IOHIDSystem `HIDIdleTime` |
|---|---|---|---|
| mouse move, nil → session tap | reset in one run, not in another | reset | reset |
| shift key, nil → session tap | not reset | not reset | not reset |
| mouse move, private → session tap | reset | reset | reset |
| mouse move, nil → HID tap | reset | reset | not reset |
| mouse move, hidSystemState → HID tap | reset in one run, not in another | same as HID | reset |
| shift key, hidSystemState → HID tap | reset | reset | not reset |
| mouse move, combinedSessionState → HID tap | reset | reset | reset |

Conclusions:

- `.hidSystemState` is reset by most synthetic events, especially those
  posted at the HID tap, which is what automation tools generally use. It
  can't separate agent input from real input.
- IOHIDSystem's `HIDIdleTime` is inconsistent as well.
- A listen-only `CGEventTap` sees every event, and the
  `eventSourceUnixProcessID` field tells them apart: posted events carry the
  posting process's pid (measured: the test tool's pid for every variant
  above), and hardware events carry 0. That's what
  `HardwareInputMonitor` (Core/Sources/DimSystem/SystemServices.swift) uses.

## Caveats

- The tap needs **Input Monitoring** permission (System Settings › Privacy &
  Security › Input Monitoring). Without it Gloaming falls back to
  `.combinedSessionState`, so agent input wakes the screen: the safe
  direction for burn-in, but it won't stay dark while agents work.
- Secure Event Input (password fields) hides keystrokes from taps. Mouse and
  trackpad input still arrive, and the effect is only that a key press
  might not wake the screen; moving the pointer always does.
- If macOS disables the tap (timeout), Gloaming re-enables it and treats the
  gap as activity.
- An agent that drives the Mac through a virtual HID device (rather than
  posting CGEvents) would look like hardware. None of the common tools do.

The test tools are reproducible: see the "agent input" section in
`docs/manual-test-checklist.md`.
