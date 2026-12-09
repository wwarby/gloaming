<!-- shared: wwarby/claude-config knowledge/solutions/apple-platforms.md @ 11605c7 -->
# Apple platforms

## Build numbers go backwards
- **Cause:** build number from the commit count; squash merges shrink it, and Sparkle and App Store Connect compare it.
- **Fix:** UTC `yyyymmddHHMM` (`date -u +%Y%m%d%H%M`). Local time or `%y` can also misorder.

## Swift type clashes with Foundation
- **Symptom:** confusing ambiguity errors.
- **Fix:** never name a type after a Foundation type (for example `Scanner`).

## Snapshot tests render blank areas
- **Cause:** `ImageRenderer` can't draw scroll views, text fields or pickers.
- **Fix:** split out a `…Content` view without them and snapshot that.

## Private APIs in a non-store Mac app
- Load with `dlopen`, never link them, and never crash when they're missing (gloaming).

## Store and sync gotchas
See `store-release` → Apple (review queue, first IAP, app records, CloudKit schema).
