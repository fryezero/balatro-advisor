#!/usr/bin/env bash
# Plays seeded Balatro runs on autopilot with the advisor and records the results.
#
# Every instance runs with HOME pointed at a throwaway sandbox, so saves, profile, mods and logs are
# separate from your real game, and Steam is never initialised (no achievements, no stats).
#
#   harness/run.sh --runs 40 --parallel 4 --label baseline
#   harness/run.sh --runs 40 --parallel 4 --label candidate --advisor /path/to/other/mod/BalatroAdvisor
#   harness/summarize.py harness/results/baseline.jsonl harness/results/candidate.jsonl
set -euo pipefail

main() {
    ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    RUNS=10; PARALLEL=""; NICE=10; LABEL="run"; DECK="Red Deck"; STAKE=1; PREFIX="ADV"; START=1
    ADVISOR="$ROOT/mod/BalatroAdvisor"; HMOD="$ROOT/harness/mod/BalatroAdvisorHarness"; OUT_DIR="$ROOT/harness/results"; TRACE=false; DRAW=0; TIMEOUT=7200
    SPEED=64; STEPS=2; PUMPS=5; MINIMIZE=true; OVERRIDES=""; JIT=false; HUD=false; KEYS=false; SEED_LIST=""; ENDLESS=false; MAX_ANTE=16
    SANDBOX_ROOT="${HARNESS_SANDBOX:-${TMPDIR:-/tmp}/balatro-advisor-harness}"
    REAL_SAVE="$HOME/Library/Application Support/Balatro"
    GAME_DIR="${BALATRO_DIR:-$HOME/Library/Application Support/Steam/steamapps/common/Balatro}"

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --runs) RUNS="$2"; shift 2 ;;
            --parallel) PARALLEL="$2"; shift 2 ;;
        --nice) NICE="$2"; shift 2 ;;
            --label) LABEL="$2"; shift 2 ;;
            --deck) DECK="$2"; shift 2 ;;
            --stake) STAKE="$2"; shift 2 ;;
            --seed-prefix) PREFIX="$2"; shift 2 ;;
            --start) START="$2"; shift 2 ;;
            --seeds) SEED_LIST="$2"; shift 2 ;;   # explicit comma-separated seeds, e.g. ADV1053,ADV1097
            --advisor) ADVISOR="$2"; shift 2 ;;
        --harness-mod) HMOD="$2"; shift 2 ;;   # frozen copy of the autopilot, to keep a series comparable
            --out-dir) OUT_DIR="$2"; shift 2 ;;
            --timeout) TIMEOUT="$2"; shift 2 ;;
            --speed) SPEED="$2"; shift 2 ;;
            --steps) STEPS="$2"; shift 2 ;;
        --pumps) PUMPS="$2"; shift 2 ;;
            --trace) TRACE=true; shift ;;
            --draw) DRAW="$2"; shift 2 ;;
            --show) MINIMIZE=false; shift ;;
            --jit) JIT=true; shift ;;
        --hud) HUD=true; shift ;;      # also run the advisor's own panel (tests the display code)
        --keys) KEYS=true; HUD=true; shift ;;  # play through the [1] / [Space] hotkeys instead of pressing buttons directly
            --set) OVERRIDES+="$2, "; shift 2 ;;   # advisor config override, e.g. --set allow_skip=false
            --endless) ENDLESS=true; shift ;;
            --max-ante) MAX_ANTE="$2"; shift 2 ;;
            -h|--help) sed -n 2,10p "$0"; exit 0 ;;
            *) echo "Unknown option: $1" >&2; exit 1 ;;
        esac
    done

    # Default to one instance per fast core (not the efficiency cores): past that, instances only slow
    # each other down and the machine stops being usable. They also run at low priority.
    if [[ -z "$PARALLEL" ]]; then
        eff="$(sysctl -n hw.perflevel2.physicalcpu 2>/dev/null || sysctl -n hw.perflevel1.physicalcpu 2>/dev/null || echo 0)"
        total="$(sysctl -n hw.physicalcpu 2>/dev/null || echo 4)"
        PARALLEL=$(( total - eff ))
        (( PARALLEL < 2 )) && PARALLEL=2
    fi

    [[ -f "$GAME_DIR/liblovely.dylib" ]] || { echo "Lovely not found in $GAME_DIR" >&2; exit 1; }
    [[ -d "$REAL_SAVE/Mods/smods" ]] || { echo "Steamodded not found in $REAL_SAVE/Mods" >&2; exit 1; }
    [[ -f "$ADVISOR/main.lua" ]] || { echo "Advisor not found at $ADVISOR" >&2; exit 1; }

    mkdir -p "$OUT_DIR"
    OUT="$OUT_DIR/$LABEL.jsonl"
    : > "$OUT"
    RUN_DIR="$SANDBOX_ROOT/$LABEL"
    rm -rf "$RUN_DIR"; mkdir -p "$RUN_DIR"

    pids=()
    cleanup() { for p in "${pids[@]:-}"; do kill "$p" 2>/dev/null || true; done; }
    trap cleanup EXIT INT TERM

    # One shared seed queue: each instance claims the next unplayed seed
    mkdir -p "$RUN_DIR/queue"
    seeds=""
    if [[ -n "$SEED_LIST" ]]; then
        IFS=',' read -r -a seed_arr <<< "$SEED_LIST"
        RUNS=${#seed_arr[@]}
    else
        seed_arr=()
        for ((i = START; i < START + RUNS; i++)); do seed_arr+=("$(printf '%s%04d' "$PREFIX" "$i")"); done
    fi
    for s in "${seed_arr[@]}"; do
        seeds+="\"$s\","
        : > "$RUN_DIR/queue/$s"
    done
    (( PARALLEL > RUNS )) && PARALLEL=$RUNS

    for ((w = 0; w < PARALLEL; w++)); do

        SB="$RUN_DIR/w$w"
        SAVE="$SB/Library/Application Support/Balatro"
        mkdir -p "$SAVE/Mods" "$SAVE/1"
        cp -R "$REAL_SAVE/Mods/smods" "$REAL_SAVE/Mods/DVPreview" "$SAVE/Mods/"
        cp -R "$ADVISOR" "$SAVE/Mods/BalatroAdvisor"
        cp -R "$HMOD" "$SAVE/Mods/BalatroAdvisorHarness"
        # Same unlocks as the real profile, so the Joker pool matches what you actually see
        for f in profile.jkr meta.jkr; do
            [[ -f "$REAL_SAVE/1/$f" ]] && cp "$REAL_SAVE/1/$f" "$SAVE/1/$f"
        done

        cat > "$SB/config.lua" <<CFG
    return {
        label = "$LABEL", seeds = { $seeds }, deck = "$DECK", stake = $STAKE,
        queue_dir = "$RUN_DIR/queue",
        out = "$SB/results.jsonl", trace = $TRACE, draw_every = $DRAW, speed = $SPEED, steps = $STEPS, pumps = $PUMPS,
        minimize = $MINIMIZE, overrides = { $OVERRIDES }, jit = $JIT, hud = $HUD, keys = $KEYS,
        endless = $ENDLESS, max_ante = $MAX_ANTE,
    }
CFG
        (
            cd "$GAME_DIR"
            # exec, so the PID we track (and stop on timeout) is the game itself
            HOME="$SB" BALATRO_HARNESS_CONFIG="$SB/config.lua" DYLD_INSERT_LIBRARIES="$GAME_DIR/liblovely.dylib" \
                exec "$GAME_DIR/Balatro.app/Contents/MacOS/love" > "$SB/stdout.log" 2>&1
        ) &
        pids+=("$!")
        renice "$NICE" -p "$!" > /dev/null 2>&1 || true
    done

    echo "Started ${#pids[@]} instance(s) at nice $NICE for $RUNS run(s): label=$LABEL deck=$DECK stake=$STAKE"
    deadline=$((SECONDS + TIMEOUT))
    while :; do
        alive=0
        for p in "${pids[@]}"; do kill -0 "$p" 2>/dev/null && alive=$((alive + 1)); done
        [[ $alive -eq 0 ]] && break
        if (( SECONDS > deadline )); then echo "Timed out after ${TIMEOUT}s; stopping." >&2; cleanup; break; fi
        sleep 2
    done
    trap - EXIT INT TERM

    cat "$RUN_DIR"/w*/results.jsonl > "$OUT" 2>/dev/null || true
    echo "Results: $OUT   (sandbox + logs: $RUN_DIR)"
    python3 "$ROOT/harness/summarize.py" "$OUT"
}

main "$@"; exit
