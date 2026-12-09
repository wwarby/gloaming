<!-- shared: wwarby/claude-config knowledge/solutions/github-actions.md @ 11605c7 -->
# GitHub Actions

## Minutes run out, CI and Copilot reviews stop

- **Symptom:** workflows queue or fail with a billing or spending-limit error; Copilot code reviews never arrive.
- **Cause:** private repos get 2,000 Actions minutes a month on William's plan, and a macOS runner counts 10× (a 6-minute macOS job costs 60). Since 1 June 2026 Copilot code review also runs on Actions minutes ([changelog](https://github.blog/changelog/2026-04-27-github-copilot-code-review-will-start-consuming-github-actions-minutes-on-june-1-2026/)). In December 2026 one project's push-and-PR CI used the whole month by the 7th; `spectra-space` runs tests on `macos-latest` on every push and PR.
- **Current state:** minutes used up until **1 January 2027**, when they reset. Until then no hosted CI runs and Copilot won't review: don't report it, don't ask William about it, merge without waiting for them. Delete this paragraph after that date.
- **Prevention:**
  - No new or widened GitHub-hosted workflow on a private repo without William's OK. Run tests locally or in the cloud session and say so in the PR.
  - Public repos (`-site` repos, open-source apps) get free standard runners: CI there is fine.
  - Where a private repo keeps CI: `ubuntu-latest` only (never macOS), `concurrency` with `cancel-in-progress: true`, `paths` filters, no `schedule` triggers that run when nothing changed.
