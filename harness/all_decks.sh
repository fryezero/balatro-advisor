#!/usr/bin/env bash
# Benchmark Balatro Advisor across all 15 vanilla decks (plus optional Red Gold Stake).
# Usage:
#   harness/all_decks.sh [--runs 10] [--parallel 4] [--nice 15] [--label base15] [--start 2001] [--no-gold]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNS=10
PARALLEL=4
NICE=15
LABEL="all15"
START=2001
INCLUDE_GOLD=true

while [[ $# -gt 0 ]]; do
    case "$1" in
        --runs) RUNS="$2"; shift 2 ;;
        --parallel) PARALLEL="$2"; shift 2 ;;
        --nice) NICE="$2"; shift 2 ;;
        --label) LABEL="$2"; shift 2 ;;
        --start) START="$2"; shift 2 ;;
        --no-gold) INCLUDE_GOLD=false; shift ;;
        -h|--help) sed -n 2,5p "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

CONFIGS=(
    "red|Red Deck|1"
    "blue|Blue Deck|1"
    "yellow|Yellow Deck|1"
    "green|Green Deck|1"
    "black|Black Deck|1"
    "magic|Magic Deck|1"
    "nebula|Nebula Deck|1"
    "ghost|Ghost Deck|1"
    "abandoned|Abandoned Deck|1"
    "checkered|Checkered Deck|1"
    "zodiac|Zodiac Deck|1"
    "painted|Painted Deck|1"
    "anaglyph|Anaglyph Deck|1"
    "plasma|Plasma Deck|1"
    "erratic|Erratic Deck|1"
)
if $INCLUDE_GOLD; then
    CONFIGS+=("red_gold|Red Deck|8")
fi

FILES=()
for entry in "${CONFIGS[@]}"; do
    IFS='|' read -r tag deck stake <<< "$entry"
    lbl="${LABEL}_${tag}"
    "$ROOT/harness/run.sh" \
        --runs "$RUNS" \
        --parallel "$PARALLEL" \
        --nice "$NICE" \
        --label "$lbl" \
        --deck "$deck" \
        --stake "$stake" \
        --start "$START" >/dev/null
    FILES+=("$ROOT/harness/results/${lbl}.jsonl")
done

python3 - "${FILES[@]}" <<'PY'
import json, sys

print(f"{'Deck / Mode':24s} {'Runs':>4s} {'Wins':>4s} {'Win%':>6s} {'Blinds':>6s} {'DeckSz':>6s} {'Loss$':>6s} {'Errs':>4s} {'FSBad':>5s}")
print("-" * 74)
tot_r = tot_w = tot_e = 0
w_white_r = w_white_w = 0
for path in sys.argv[1:]:
    runs = []
    for line in open(path):
        if not line.strip(): continue
        d = json.loads(line)
        if d.get("type") == "run": runs.append(d)
    if not runs: continue
    n = len(runs)
    w = sum(1 for r in runs if r.get("won"))
    losses = [r for r in runs if not r.get("won")]
    bl = sum(r.get("progress", 0) for r in runs) / n
    ds = sum(r.get("deck_size", 52) for r in runs) / n
    ld = sum(r.get("dollars", 0) for r in losses) / max(1, len(losses)) if losses else 0.0
    errs = sum(len(r.get("errors") or []) for r in runs)
    fsb = sum(r.get("fast_mismatch", 0) for r in runs)
    name = f"{runs[0].get('deck','?')} (S{runs[0].get('stake',1)})"
    print(f"{name:24s} {n:4d} {w:4d} {100*w/n:5.1f}% {bl:6.2f} {ds:6.1f} {ld:6.1f} {errs:4d} {fsb:5d}")
    tot_r += n; tot_w += w; tot_e += errs
    if runs[0].get("stake", 1) == 1:
        w_white_r += n; w_white_w += w
print("-" * 74)
if w_white_r:
    print(f"{'ALL 15 DECKS (White)':24s} {w_white_r:4d} {w_white_w:4d} {100*w_white_w/w_white_r:5.1f}%")
print(f"{'GRAND TOTAL':24s} {tot_r:4d} {tot_w:4d} {100*tot_w/max(1,tot_r):5.1f}%  errors={tot_e}")
PY
