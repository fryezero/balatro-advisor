#!/usr/bin/env bash
# Runs the advisor's logic tests without launching Balatro. Needs LuaJIT (brew install luajit).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MOD="$ROOT/mod/BalatroAdvisor"
luajit "$ROOT/tests/test_fast_sim.lua" "$MOD"
luajit "$ROOT/tests/test_joker_order.lua" "$MOD/advisor_engine.lua"
luajit "$ROOT/tests/test_held_consumables.lua" "$MOD"
luajit "$ROOT/tests/test_outlook.lua" "$MOD"
luajit "$ROOT/tests/test_analyze.lua" "$MOD"
luajit "$ROOT/tests/test_shop.lua" "$MOD"
luajit "$ROOT/tests/test_blind.lua" "$MOD"
luajit "$ROOT/tests/test_decks.lua" "$MOD"
luajit "$ROOT/tests/test_endless.lua" "$MOD"
luajit "$ROOT/tests/test_v5.lua" "$MOD"
luajit "$ROOT/tests/test_quick_actions.lua" "$MOD"
luajit "$ROOT/tests/test_auto_play.lua" "$MOD"
luajit -bl "$MOD/save_sync.lua" >/dev/null && echo "syntax ok: save_sync.lua"
