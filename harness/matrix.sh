#!/usr/bin/env bash
# Multi-stake & multi-deck benchmark suite for Balatro Advisor.
# Runs at low CPU priority with modest parallelism so the machine stays responsive.
#
# Usage:
#   harness/matrix.sh [--runs 20] [--parallel 3] [--label v32] [--start 1001]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNS=12
PARALLEL=3
NICE=15
LABEL="matrix"
START=1001

while [[ $# -gt 0 ]]; do
    case "$1" in
        --runs) RUNS="$2"; shift 2 ;;
        --parallel) PARALLEL="$2"; shift 2 ;;
        --nice) NICE="$2"; shift 2 ;;
        --label) LABEL="$2"; shift 2 ;;
        --start) START="$2"; shift 2 ;;
        -h|--help) sed -n 2,7p "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

CONFIGS=(
    "red_white|Red Deck|1"
    "red_gold|Red Deck|8"
    "plasma_white|Plasma Deck|1"
    "black_white|Black Deck|1"
)

FILES=()
for entry in "${CONFIGS[@]}"; do
    IFS='|' read -r tag deck stake <<< "$entry"
    lbl="${LABEL}_${tag}"
    echo ""
    echo ">>> Running $lbl ($deck, Stake $stake, $RUNS runs, parallel=$PARALLEL, nice=$NICE)"
    "$ROOT/harness/run.sh" \
        --runs "$RUNS" \
        --parallel "$PARALLEL" \
        --nice "$NICE" \
        --label "$lbl" \
        --deck "$deck" \
        --stake "$stake" \
        --start "$START"
    FILES+=("$ROOT/harness/results/${lbl}.jsonl")
done

echo ""
echo "================ MATRIX SUMMARY ================"
python3 "$ROOT/harness/summarize.py" "${FILES[@]}"
for f in "${FILES[@]}"; do
    echo ""
    python3 "$ROOT/harness/autopsy.py" "$f"
done
