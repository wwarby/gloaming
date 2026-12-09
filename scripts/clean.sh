#!/usr/bin/env bash
# Measures Gloaming's disk footprint and deletes regenerable output.
#
#   scripts/clean.sh                  dry run: list every item with its size, delete nothing
#   scripts/clean.sh --apply          delete the items marked "Will delete"
#   scripts/clean.sh --apply --deep   also delete the build folders (slow to rebuild)
#
# Every path this project writes lives under <repo>/scratch/ (git-ignored):
#   scratch/DerivedData   xcodebuild output (kept unless --deep)
#   scratch/core-build    swift build/test output for Core/ (kept unless --deep)
#   scratch/release       archives, notarization zips and DMGs from scripts/release.sh
#   scratch/functional    Tests/Functional output (probe binary, screenshots, prefs backup)
#   scratch/*             any other loose temp file
# Worktrees live in .worktrees/ (git-ignored) and are removed with
# `git worktree remove`, never by this script.
# Plus Core/.build and Core/.swiftpm if someone ran swift without --scratch-path.
# Nothing outside the repo is touched. Compatible with macOS's bash 3.2.
set -euo pipefail

APPLY=0; DEEP=0
for arg in "$@"; do
  case "$arg" in
    --apply) APPLY=1 ;;
    --deep) DEEP=1 ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ ! -f "$ROOT/project.yml" ]] || ! grep -q '^name: Gloaming$' "$ROOT/project.yml"; then
  echo "Refusing to run: $ROOT is not the Gloaming repository." >&2
  exit 1
fi
SCRATCH="$ROOT/scratch"

human() { awk -v k="$1" 'BEGIN { split("K M G T", u, " "); i = 1; while (k >= 1024 && i < 4) { k /= 1024; i++ }
                                printf (i == 1 ? "%d%s" : "%.1f%s"), k, u[i] }'; }
size_kb() { du -sk "$1" 2>/dev/null | awk '{print $1}'; }
free_kb() { df -k /System/Volumes/Data | awk 'NR == 2 {print $4}'; }

echo "Free space: $(df -h /System/Volumes/Data | awk 'NR == 2 {print $4 " of " $2}')"
echo "Biggest folders in this checkout:"
for p in "$ROOT"/* "$ROOT"/.[!.]*; do if [[ -d "$p" ]]; then printf '%s\t%s\n' "$(size_kb "$p")" "${p#$ROOT/}"; fi; done |
  sort -rn | head -5 | while IFS=$'\t' read -r kb name; do printf '  %8s  %s\n' "$(human "${kb:-0}")" "$name"; done

# Only processes that belong to this checkout count: other projects have their
# own release.sh and builds running at the same time.
running=""
pids="$(pgrep -if "xcodebuild|swift-(build|test|frontend)|scratch/core-build|functional-test.sh|release.sh|notarytool submit" | paste -sd, - || true)"
if [[ -n "$pids" ]]; then
  # One lsof call for every candidate's working directory ("p<pid>" then "n<path>").
  cwds="$(lsof -a -d cwd -Fn -p "$pids" 2>/dev/null | awk '/^p/ {p = substr($0, 2)} /^n/ {print p " " substr($0, 2)}' || true)"
  for pid in ${pids//,/ }; do
    cmd="$(ps -o command= -p "$pid" 2>/dev/null || true)"
    cwd="$(awk -v p="$pid" '$1 == p {sub(/^[^ ]+ /, ""); print}' <<< "$cwds")"
    if [[ "$cmd" == *"$ROOT"* || "$cwd" == "$ROOT" || "$cwd" == "$ROOT"/* ]]; then
      running+="  $pid $cmd"$'\n'
    fi
  done
fi
running="${running%$'\n'}"
if [[ -n "$running" ]]; then
  echo "Still running:"; echo "$running"
fi

DELETE=(); KEEP=()
for p in "$SCRATCH"/* "$ROOT/Core/.build" "$ROOT/Core/.swiftpm" "$ROOT/.build"; do
  [[ -e "$p" ]] || continue
  case "$(basename "$p")" in
    DerivedData|core-build) if [[ $DEEP == 1 ]]; then DELETE+=("$p"); else KEEP+=("$p"); fi ;;
    *) DELETE+=("$p") ;;
  esac
done

echo "Will delete:"
total=0
for p in ${DELETE[@]+"${DELETE[@]}"}; do
  kb="$(size_kb "$p")"; total=$((total + ${kb:-0}))
  printf '  %8s  %s\n' "$(human "${kb:-0}")" "${p#$ROOT/}"
done
[[ ${#DELETE[@]} == 0 ]] && echo "  (nothing)"
# Nothing this project makes needs a judgement call today; list such items here if that changes.
echo "Needs your call:"
echo "  (nothing)"
echo "Keeping (--deep to include):"
for p in ${KEEP[@]+"${KEEP[@]}"}; do printf '  %8s  %s\n' "$(human "$(size_kb "$p")")" "${p#$ROOT/}"; done
[[ ${#KEEP[@]} == 0 ]] && echo "  (nothing)"

if [[ $APPLY != 1 ]]; then echo "Dry run: $(human $total) would be freed. Re-run with --apply."; exit 0; fi
if [[ -n "$running" ]]; then echo "Refusing to delete while the project is building or testing." >&2; exit 1; fi

before="$(free_kb)"
for p in ${DELETE[@]+"${DELETE[@]}"}; do
  case "$p" in
    "$SCRATCH"/*|"$ROOT/Core/.build"|"$ROOT/Core/.swiftpm"|"$ROOT/.build") rm -rf -- "$p" ;;
    *) echo "skipping unexpected path $p" >&2 ;;
  esac
done
after="$(free_kb)"
echo "Freed $(human $((after > before ? after - before : 0))); $(df -h /System/Volumes/Data | awk 'NR == 2 {print $4}') free."
