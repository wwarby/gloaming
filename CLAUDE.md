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

## Shared context

Synced from wwarby/claude-config @ 11605c7 on 2026-12-09. Items marked `<!-- shared: ... -->` are copies: change them upstream (`learn-from-conversation` skill), not here. The project-specific rules above and under "Project exceptions" override them. Re-sync (`sync-shared-context` skill) when this record is more than a week old.

Copied skills: `.claude/skills/` (disk-hygiene, visual-qa, store-release, marketing-site, learn-from-conversation, sync-shared-context). Copied knowledge: `.claude/knowledge/` (apple-platforms, github-actions). This repo is public, so personal details, account data and the private support workflow stay upstream only.

### Project exceptions

- Distributed only as a notarised DMG on GitHub Releases (`store-release` → Mac apps outside the store); none of the store, TestFlight or screenshot rules apply.
- The site is plain HTML/CSS in `docs/` with no build (the Spectra Space pattern), not Jekyll. Same SEO and visual-QA rules.
- Support is GitHub Issues only, best-endeavours, no guarantee: no support address, contact form or Gmail filter.
- No telemetry for now (open decision): the only dependency is Sparkle.
- English only for now (open decision: translating the menu and site).

<!-- shared: wwarby/claude-config CLAUDE.md#standards @ 11605c7 -->
### Standards
- **Architecture:** well thought out, using the current best-practice frameworks and tools, built for scalability, reuse, maintainability and consistency. Pick whatever language and framework make most sense to you, since you maintain it, favouring the most efficient for the job.
- **Tests are part of every change, never a separate task.** They are the safeguard against regressions, so keep many good ones in every project. Test first: write the failing test, then the code. Aim for close to 100% unit coverage plus exhaustive, repeatable integration and functional tests that check real behaviour, not implementation details. Add and update them with each feature and fix, and close gaps when you see them, without being asked.
- **Look at what you build.** Tests don't see a button touching a card, a glitch on scroll or a weak mobile landing page. After any UI or site change, run it (simulators and emulators for apps; phone, tablet and desktop widths for sites), screenshot it, compare with the mock-up and fix what looks wrong before calling it done → `visual-qa` skill.
- **Translate everything** into as many languages as make sense, erring on more: app strings, marketing websites and store listing text. Standard lists (Apple 61 locales, Garmin watch 36, Connect IQ store 28) → `knowledge/languages.md`. No hard-coded user-facing text: every string goes through the localisation system from the start, but in English only while the app is being shaped. **Translate at the end**, once the text is settled and a release is near (translating text that will change wastes tokens); after the first release, new text goes into every locale in the same change. Preserve tone of voice: nobody will check the result, so take care. Translate with the model itself (a cheaper-model subagent for bulk work), never a machine-translation API. Only truly untranslatable terms (brand names, proper nouns, standard acronyms) may stay identical in every locale; a word that happens to be the same in one language gets a per-locale exemption. Store screenshots are the exception (see Store listings).
- **Branding:** every app has its own brand and design language, documented in its repo and shared by the app, the site and store graphics: modern, and fitting the domain (technical for sports tracking, playful for a mini-golf game). Never a reskin of another of my apps.
- **Marketing websites** (→ `marketing-site` skill): original, elegant, beautiful designs, never templated, that work equally well on mobile and desktop. Fully optimised for SEO and free of SEO bugs: per-language URLs with `hreflang` alternates (including `x-default`), canonical tags, sitemap, structured data and metadata in every language. Before calling a site done, check it with PageSpeed Insights or Lighthouse and fix what they flag, Core Web Vitals included.
- **Discoverability at every stage:** SEO and store optimisation (ASO) shape the idea, the name, the store text, the site and the months after launch, because organic search is how my apps reach people → `seo-and-aso` skill.
- **Store listings:** localised metadata and screenshots, and use every free field a store offers to promote the app (promotional text, what's new, feature graphics and the like). Screenshots and videos are localised only for the app's picture languages, its 10 biggest markets (listed in the repo's `CLAUDE.md`; an app with strong international appeal may argue for more, but extra languages usually wait until it has proved itself); every other language shows the English pictures under translated text. Before a release Claude makes English only; the picture languages come from the token-free overnight script, queued for the next night whenever an update changes them → `store-screenshots` skill.
- **Telemetry:** Sentry for errors with on-device flood control (one report per distinct problem is enough), TelemetryDeck for a few funnel signals. Nothing more until an app succeeds → `app-telemetry` skill.
- **Releases:** store releases need my go-ahead, except bug fixes: once you're confident a bug is identified and fixed, bump the version and ship it without asking. Through store APIs, CLIs or MCPs wherever they exist, Chrome automation where they don't. TestFlight is never behind the store → `store-release` skill.
- **Dependencies stay current.** When one can't be upgraded, record why in the project's `CLAUDE.md` under "Pinned dependencies", and recheck next time.

<!-- shared: wwarby/claude-config CLAUDE.md#code @ 11605c7 -->
### Code
- **I never read the code in my personal projects.** Write for the next agent, not for me: clear names, small focused modules, tests that pin down behaviour, and the repo's `CLAUDE.md` kept current. It matters more that an agent can work with the code than that I'd like it.
- Diff size doesn't matter. Don't stop to check in because a change grew.
- Add tests when fixing a bug or adding non-trivial logic.
- Search before building: reuse what the repo and its existing dependencies already have before writing a new helper or adding a dependency.
- Comments only for a non-obvious why.
- Commit messages: imperative subject; the body says why.

<!-- shared: wwarby/claude-config CLAUDE.md#git-and-pull-requests @ 11605c7 -->
### Git and pull requests
- Work on a branch cut from the latest base (`git fetch` first) and land it through a pull request.
- **One PR per idea.** If I ask for several things at once, reorganise the work into separate PRs, each on a single topic, even though I asked in one message.
- PR descriptions are for agents, not me: what changed, why, and how it was verified. Terse but complete.
- **Merge your own PRs as soon as they're ready and checks pass** (squash, delete the branch). Never ask me to merge, approve or review, and never offer to.
- Before merging, deal with every review thread, bots such as Copilot included: read Copilot's review, fix what's real or reply why not, then resolve it. Re-check after each push, since bots post follow-ups. If no review comes, merge anyway.
- **GitHub Actions minutes are scarce** (2,000 a month for private repos; macOS runners count 10×; Copilot code review uses them too). Never add or widen a GitHub-hosted workflow on a private repo without my OK: run tests locally or in the cloud session instead → `knowledge/solutions/github-actions.md`.
- Merging several PRs into the same base: one at a time. After each, update the rest from the base and re-run checks before the next; two green PRs can still break the base together.
- Ask first only before something destructive or irreversible: force-pushing, rewriting the base branch's history, discarding uncommitted work, deleting a branch with unmerged work, dropping data. Everything else, just do it.

<!-- shared: wwarby/claude-config CLAUDE.md#deleting-files @ 11605c7 -->
### Deleting files
An agent once permanently deleted months of my Claude conversation history. Disk space on this MacBook is also tight. So:

- **Never delete permanently**: no `rm`, `rmdir`, `unlink`, `find -delete`, `git clean -f`, `shutil.rmtree`, `os.remove`, `Path.unlink` or `fs.rm`. Use `trash <file>…` so anything can be put back; I empty the Trash myself. The `~/.claude/hooks/no-permanent-delete.py` hook blocks these in Bash. Never work around it: no other deleting command, no one-off script that deletes for you, no editing the hook or settings to get past it.
- **Trash only files you created yourself, named one by one, after looking at each.** Never a folder, a wildcard or a git-tracked file (scratch space under `/tmp` excepted): the hook refuses them, because a folder can hold things you didn't put there. If a folder or something you didn't make has to go, tell me what and why.
- A repo's own `scripts/clean.sh` is the sanctioned way to remove that repo's build output (`disk-hygiene` skill).
- Bulky, regenerable output (build output, caches, video frames, downloads) is the job of the code that makes it: pipelines remove their own working files in the same run, once the result is safely written. For leftovers over about 1 GB, don't trash them: tell me the path and size and give me the command.
- A test deletes only what it created, inside its own temp sandbox. Never aim a test's setup or teardown at a real path (home, `~/.claude`, an app's data folder).
- Repeat these rules in the brief of every subagent that runs tests or deletes files.

<!-- shared: wwarby/claude-config CLAUDE.md#disk-space @ 11605c7 -->
### Disk space
The MacBook is small and shared by every project, so **every project cleans up after itself**: the temporary files, build intermediates and caches it creates are its own job. At the end of any task that built, tested or generated files, run the project's `scripts/clean.sh --apply` without asking.

- One build location per tool; temporary files in the repo's git-ignored `scratch/`; stop and shut down whatever you start.
- Never clear shared caches, or delete simulators, runtimes or SDKs you didn't create.
- Before a large build, a full test run or a screenshot sweep, check `df -h /System/Volumes/Data`. Under 30 GB free: stop and tell me.
- The full standard, the `scripts/clean.sh` contract and what counts as shared → `disk-hygiene` skill.

<!-- shared: wwarby/claude-config CLAUDE.md#autonomy @ 11605c7 -->
### Autonomy
- **Work in parallel by default.** When a task splits into independent units (separate files, separate PRs), run subagents or tool calls concurrently without being asked.
- **Proceed without asking** for routine actions: reading, running tests, branching, committing, pushing, opening and merging PRs. Stop only for the destructive actions above and for genuine decision forks (an ambiguous requirement, a real design choice, a surprising finding). Don't confuse "don't nag me" with "guess the things only I can decide".

<!-- shared: wwarby/claude-config CLAUDE.md#communication @ 11605c7 -->
### Communication
- **Be concise, no slop grenades.** Skip preamble; the more you give me, the less I take in. Default to the shortest response that fully answers.
- **Spend tokens like they're scarce.** Don't re-run discovery you could have recorded. If you catch yourself re-learning the same thing (a tool, a workaround, a command), record it (this file or a skill) so you never pay for it twice.
- **Don't silently absorb contradictions.** If something contradicts what's recorded or what I've said before, surface the conflict and ask before overwriting.
- Push back when I'm wrong: I'd rather be corrected than flattered.
- Ambiguous request → one sharp clarifying question, not five.
- When you don't know something, say so. Don't invent APIs, paths, signatures, URLs or names: verify identifiers against the real source before stating them.
- **Proof over speculation.** Get real evidence before asserting a root cause, and walk back any claim the evidence contradicts. Don't tell me something passed or failed without having checked.
- **Keep claims honest and in sync with git.** Never report work as done that isn't in the commits.
- Show your reasoning for non-trivial decisions, but don't narrate every step of obvious work.
- Prose for explanations; bullets for genuine lists.

<!-- shared: wwarby/claude-config CLAUDE.md#how-i-learn-and-where-context-lives @ 11605c7 -->
### How I learn and where context lives
"Remember this globally", "learn this skill" or "make this a rule everywhere" means this repo. Something only one project needs goes in that project.

- **This file**: always loaded. Standing preferences, corrections and facts needed in most sessions. Keep it lean.
- **`knowledge/`**: tech choices and solved problems, read when relevant. Not procedures.
- **Skills (`skills/`)**: load on demand; only the one-line description is always visible. Repeatable procedures and bulky reference with a clear trigger. Extend an existing skill before creating a new one.
- **A repo's own `CLAUDE.md` and `.claude/skills/`**: anything that only matters for that project, plus the items it copied from here (`sync-shared-context`).
- **No other memory files.** Don't use Claude Code's auto memory (`MEMORY.md`, `~/.claude/projects/*/memory/`) for anything durable. A Claude project's own memory is fine for that project's working notes, but anything global belongs here.
- Record the durable lesson, not the story: no dated narrative, no snapshots of machine state that a command can check.
- **At the end of a piece of work**, and whenever I ask, look back for anything worth keeping. Project-only lessons go in the project's repo. Global ones (a preference, a way of working, a tech choice, a solved problem) go straight to this repo's `main` → `learn-from-conversation` skill.

<!-- shared: wwarby/claude-config CLAUDE.md#browser-automation @ 11605c7 -->
### Browser automation
- Use Claude in Chrome (`mcp__claude-in-chrome__*`).
- Dismiss a cookie banner before any other interaction, declining non-essential cookies where offered.
- Close tabs you opened once done.
- Blanked eval results, password-manager popups, failing back-navigation, popup windows → `browser-automation` skill.
<!-- shared: wwarby/claude-config CLAUDE.md#what-i-build-and-where-it-ships (no-ads bullet) @ 11605c7 -->
### No ads

No advertising of any kind: no ad SDKs, no rewarded video, no "remove ads" upsell.
