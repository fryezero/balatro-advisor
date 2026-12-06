# Balatro Advisor

An in-game Steamodded advisor for **Balatro**. It recommends what to play and discard, played-card and Joker order, Tarot/Planet/Spectral uses, Shop buy/sell/swap/reroll decisions and Booster Pack picks, without leaving the game. Every recommendation comes from its own tested scoring engine and is measured by an autopilot harness that plays thousands of full runs.

> **Using an AI coding agent on another computer?** Just point it to this repo:
> *"Install the Balatro Advisor mod from `https://github.com/fryezero/balatro-advisor` and verify it loads."*
> See [AGENTS.md](AGENTS.md) for the agent runbook.

---

## Features

- **Its own scoring engine (`FastSim`), checked against the real game.** A native scorer for every vanilla Joker, enhancement, edition, seal and Boss Blind effect, including the awkward ones: Vampire and Midas Mask rewriting cards before they score, Space Joker level-ups, money earned mid-hand feeding Bull and Bootstraps, The Hook's random discards, Obelisk, Hiker, DNA and more. Measured on thousands of real hands it disagrees with the game on about 1 hand in 1,000 (Divvy's Preview: about 1 in 100), so the advisor now trusts it for all vanilla Jokers and only falls back to `DV.SIM` when a modded Joker is in play.
- **Plays for the round, not the hand.** Every option is judged by the estimated chance of clearing the blind (shown in the panel), using sampled future hands from your actual deck. Unwanted cards are thrown in with a small hand to draw replacements, and The Mouth is planned for: it will not open with a hand type it cannot make again.
- **Shop decisions tied to survival.** Each Joker lineup is judged by its chance to clear the coming Boss and the two after it, simulated with the Boss's own effect where that is possible (suit and face-card debuffs, The Flint, The Arm, The Hook, The Needle, The Water). Cash is held for interest while the run is safe and spent when it is not.
- **Uses Tarots, Planets and Spectrals to build the deck,** not only to survive: as soon as a card has a worthwhile target it is recommended, with the targets, via `[4]`.
- **Safe-to-Farm Pre-Win Engine:** when your hand already beats the blind, checks risk-free farms first (**Burnt Joker**, **Mail-In Rebate**, **Trading Card**, **Purple Seals**, **Faceless**, **DNA**, **Sixth Sense**, **Vagabond**, **Gold Seals**).
- **Blueprint & Brainstorm phase swaps,** Joker ordering, played-card ordering, all 5 Booster Pack types, all Skip Tags and all Boss Blinds.
- **Feeds Ceremonial Dagger.** At Blind Select it places a Joker worth less than the Mult Dagger would gain (an expired Perishable, a grown Egg, a weak Joker) to Dagger's right, and otherwise parks Dagger on the far right so it eats nothing. The panel shows `[3] Dagger eats <Joker> (+N Mult)`.
- **Ante 8 Win vs Endless Mode & calculator toggle:** **`[M]`** switches strategy mode, **`[P]`** toggles the live score preview (`DVPreview`), and everything is configurable in **Mods → Balatro Advisor → Config**.
- **Deck-aware across all 15 vanilla decks & all 8 stakes.** Inspects actual deck composition (suits, faces, ranks, enhancements, seals, slot/hand limits, interest rules, ante scaling) and stake modifiers (Eternal, Perishable, Rental, 2-discard scaling) so Ghost, Plasma, Abandoned, Checkered, Painted, Black, Green, Nebula, Magic, Zodiac, Anaglyph, Erratic, and higher-stake runs all get tailored shop, pack, consumable, and skip advice.
- **Actionable Boss & scaling protection:** recommends selling `Luchador` against lethal Bosses or weakest Joker on `Verdant Leaf` right from the hand HUD, enforces `Cerulean Bell` forced selection on consumables, protects `Ride the Bus` and `Obelisk` across multi-hand plays, and supports `[1]` preselect + `[Space]` confirm across every screen.
- **Endless & Record-Breaking Engine (v4.0.0):**
  - **Exact Multi-Copy AM-GM Joker Ordering:** solves optimal copy splits across 1–6+ `Blueprint`/`Brainstorm` copies on 6–15+ Joker boards (e.g., `Baron+Mime`, `Triboulet/Idol+Sock/Dusk`, `Photo+Chad` — up to `3,325x` higher score on multi-copy boards) with `naneinf` / `1e12+` numeric safety.
  - **Exponential Archetype Synergy Matrix & Endless Shop Brain:** pairwise combo scoring (`Baron+Mime`, `Photo+Chad`, `Triboulet/Idol+Sock/Dusk`, `Bloodstone+Oops`, `Perkeo+BP/Observatory`, `Midas+Vampire/Ticket`, `DNA+Hologram`, `Showman`), continuous log-score ceiling, flat-to-exponential Endless pivot, dynamic rich-cash reroll scaling, and `Retcon` + `The Serpent` protection.
  - **Active Mechanics & Deep Deck-Fixing:** `Invisible Joker` pre-pop weak-Joker selling, `Perkeo` tray hygiene, active `Campfire` fuel & `Ceremonial Dagger` fodder, Hand-1 `DNA+BP` hand-size expansion, universal `Burnt`/`Mail-In`/`Mime`/`Reserved Parking` BP micro, deep `Hanged Man` thinning below 30 cards (down to 14), Secret Hand (`Flush Five` / `5oaK` / `Flush House`) scaling, held-card `Cryptid` targeting, and stacked multi-Cryptid burst chains.
- **No stutter, optional 1-key confirmation.** Analysis runs in slices of `2.5 ms` per frame; `[1]` preselects the recommendation and `[Space]` confirms it (can be toggled off in **Mods → Balatro Advisor → Config**).

### How good is it?

Measured with the autopilot harness in [`harness/`](harness/README.md), which plays full seeded runs doing exactly what the advisor says:

- **Red Deck, White Stake (400 runs, seeds `ADV1001..1400`):**

| Version | Runs won | Blinds passed (of 24) | Hands mis-scored by FastSim |
|---|---|---|---|
| v3.0.0 | 44.5% (178 of 400) | 18.2 | 10.2% |
| v3.1.0 | 70.5% (282 of 400) | 21.2 | under 0.1% |
| v3.2.0 | 76.0% (304 of 400) | 21.8 | under 0.1% |

- **v3.2 vs v3.3 on 400 seeds never used for tuning (`ADV6001..6400`):** v3.2.0 75.2%, v3.3.0 74.0%, with the same blinds passed (21.8). v3.3 plays like v3.2 apart from feeding Ceremonial Dagger, so this gap is run-to-run noise. A dozen further shop and play changes tested overnight on 2026-12-02 did not beat v3.2 on fresh seeds; they are kept as opt-in switches (see [harness/README.md](harness/README.md#experiment-switches)).

- **All 15 Vanilla Decks (White Stake, exact paired seeds `ADV2001..2010`, 150 runs) & 20-run/deck validation (`ADV2001..2020`, 300 runs, 0 errors):**

| Version | All 15 Decks Paired (`150` runs) | All 15 Decks 20/deck (`300` runs) | Ghost Deck (paired) | Red / Blue / Yellow / Abandoned (paired) |
|---|---|---|---|---|
| v3.1.0 | 74.0% (111/150, 21.4b) | — | 40% (16.5b) | 70% / 80% / 80% / 100% |
| **v3.2.0** | **82.7% (124/150, 22.2b)** | **73.7% (221/300, 0 errors)** | **90% (23.3b)** | **100% / 100% / 100% / 100%** |
| **v4.0.0** | **81.3% (122/150, 22.2b)** | — | **90% (23.3b)** | **100% / 100% / 90% / 80%** (Painted 100%, Nebula 90%) |

- **Endless & Peak-Score Paired Benchmarks (`goal_mode = "ENDLESS"`, exact paired seeds `ADV4001..4020`, 80 runs across 4 decks, 0 errors, 0.06% FastSim mismatch):**

| Deck (20 runs, White Stake) | v3.3.0 Baseline (Wins / Max / >=1B / >=1T) | **v4.0.0** (Wins / Max / >=1B / >=1T) | Geo-Mean Peak Hand |
|---|---|---|---|
| **Plasma Deck** | 14/20 / 4.93B / 2 / 0 | **14/20 / 39.6T (`3.96e13`) / 6 / 2** | **10.25x (+1.01 log10)** |
| **Ghost Deck** | 15/20 / 322M / 0 / 0 | **18/20 (90%) / 73.1M (med 1.40M) / 0 / 0** | **1.21x (+0.08 log10)** |
| **Anaglyph Deck** | 11/20 / 155M / 0 / 0 | **14/20 (70%, +3.2b) / 196M / 0 / 0** | **3.06x (+0.49 log10)** |
| **Red Deck** | 17/20 / 73.5M / 0 / 0 | **14/20 / 829M (Ante 13) / 0 / 0** | 0.80x |
| **Combined (80 runs)** | 57/80 (71.3%) / max 4.93B / 2 >=1B / 0 >=1T | **60/80 (75.0%) / max 39.6T / 6 >=1B / 2 >=1T** | **Up to 10.25x geo / 8,032x peak** |

- **Higher-Stake Ladder (`Red Deck`, paired `ADV3001..3010`, plus 30-run Gold Stake):** every hard stake from Green (S3) through Gold (S8) improved in both win rate and blinds passed (Green 30% → **40%**, Black 10% → **20%**, Blue 20% → **30%**, Purple 10% → **20%**, Orange 10% → **20%**, Gold30 3.3% → **6.7%**, Checkered Gold **20%**), with **0 errors** and **0.0%** FastSim range mismatches.

Following the advisor is not a guaranteed win, and these numbers are for an autopilot that plays every recommendation blindly.

---

## Controls & Hotkeys

| Context | Key / Button | Action |
|---|---|---|
| **Any decision** | `[1]` | **Preselect what the advisor recommends**: highlight the hand to play or discard, prep a Tarot/Planet/Spectral with its targets, focus the card to buy, sell or pick, or line up Reroll / Next Round / Skip / Play Blind. Also applies the recommended Joker order. |
| **Any decision** | `[Space]` | **Confirm** the preselected step: presses the game's own Play, Discard, Use, Buy, Sell, Select, Reroll, Next Round or Skip button. Does nothing unless a step is preselected and the game has not changed since. |
| **Hand / Shop / Buffoon Pack** | `[2]` | Preselect the **alternative**: the discard when a play is recommended (or the play when a discard is), the sell when a buy is recommended (or the buy) |
| **Hand / Shop / Blind Select** | `[3]` | **Sort Jokers** or **Blueprint/Brainstorm Phase Micro Swap** (applies immediately) |
| **Hand Selection** | `[4]` | Preselect the suggested **consumable** when using it is optional |
| **Any Mode** | `[H]` | Collapse / expand the advisor panel |
| **Any Mode** | `[P]` | Toggle live score preview calculator (`DVPreview`) ON/OFF |
| **Any Mode** | `[M]` | Toggle **Ante 8 Win** ↔ **Endless High-Score** strategy mode |

The panel button for a preselected step changes to `[Space] ...` so you can see what Space will do. `[Space]` can be turned off in **Mods → Balatro Advisor → Config**.

---

## One-Command Installation

The installers automatically install the tested compatible stack (**Lovely Injector `v0.10.0`**, **Steamodded `26.1002.0`** with the `DVPreview` UIBox crash fix & Steam achievements enabled, **Divvy's Preview `v4.1.2`**, and **Balatro Advisor**).

### macOS (Apple Silicon & Intel)
```bash
git clone https://github.com/fryezero/balatro-advisor.git
cd balatro-advisor
./scripts/install.sh
```
Then launch **Balatro Modded** from Spotlight, Raycast, or `~/Applications/Balatro Modded.app` (this injects `liblovely.dylib` and starts Steam in the background for Cloud saves & Achievements).

### Windows (PowerShell)
```powershell
git clone https://github.com/fryezero/balatro-advisor.git
cd balatro-advisor
powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1
```
Then launch **Balatro** normally from Steam.

### Linux / Steam Deck (Steam Proton)
```bash
git clone https://github.com/fryezero/balatro-advisor.git
cd balatro-advisor
./scripts/install.sh
```
In Steam, right-click **Balatro → Properties → Launch Options** and set:
```text
WINEDLLOVERRIDES="winmm=n,b" %command%
```
Then launch **Balatro** normally from Steam.

### Updating Just the Mod Later
```bash
# macOS / Linux
git pull && ./scripts/install.sh --only-mod

# Windows (PowerShell)
git pull; powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1 -OnlyMod
```

---

## Repository Layout

```text
mod/BalatroAdvisor/
├── BalatroAdvisor.json      # Steamodded mod manifest
├── config.lua               # Persistent user config (Ante8/Endless, Safe-Farm, BP Micro)
├── main.lua                 # HUD, hotkeys, Config UI, background analysis runner
├── quick_actions.lua        # [1] preselect / [Space] confirm: maps each recommendation to a game button
├── fast_sim.lua             # The scoring engine: every vanilla Joker, card effect and Boss Blind
├── advisor_engine.lua       # Play/discard decisions, round solver, Joker ordering, The Mouth planning
├── blind_advisor.lua        # Blind Select: Skip Tag vs Play, Boss threat, Joker order before a blind
├── consumable_advisor.lua   # Tarot/Planet/Spectral uses that save the current hand
├── shop_advisor.lua         # Shop: Joker value by chance to clear coming Bosses, saving, rerolls
└── pack_advisor.lua         # Booster packs, and held consumables worth using to improve the deck

tests/                       # Logic tests that run without the game (needs LuaJIT): tests/run.sh
harness/                     # Autopilot that plays seeded runs to measure changes: harness/README.md

scripts/
├── install.sh               # macOS & Linux/Steam Deck one-command installer
├── install.ps1              # Windows one-command installer (no Python needed)
├── patch_smods.py           # Idempotent Steamodded utils.lua crash fix + achievements config
└── create_macos_launcher.sh # Builds ~/Applications/Balatro Modded.app

patches/
└── smods-utils-nil-hole.patch
```

## Development

```bash
brew install luajit
tests/run.sh                                  # scoring, round solver, hand and shop decisions; no game needed
harness/run.sh --runs 200 --label my-change   # plays 200 seeded runs on autopilot in a sandbox
harness/summarize.py harness/results/base.jsonl harness/results/my-change.jsonl
```

The scoring tests pin behaviour that was checked against the game's own source or against scores the
game actually produced. The harness never touches your real save, profile or Steam account; see
[harness/README.md](harness/README.md).

---

## Troubleshooting

- **Verify the mod loaded:** Open the newest log in `<Mods>/lovely/log/` and look for:
  ```text
  Balatro Advisor v4.0 loaded (all 15 decks + Endless billions/trillions engine + AM-GM multi-copy + FastSim + quick actions)!
  ```
- **macOS didn't load mods when launched from Steam:** On macOS, always launch via **`~/Applications/Balatro Modded.app`** (or `run_lovely_macos.sh`), because Steam's macOS launch strips `DYLD_INSERT_LIBRARIES`.
- **Crash when starting a run (`engine/ui.lua:574: attempt to index field 'T' (a nil value)`):** Re-run the installer or apply `patches/smods-utils-nil-hole.patch` to `Mods/smods/src/utils.lua`.
- **Custom Steam Library path:** Pass `--game-dir "/path/to/Balatro"` (macOS/Linux) or `-GameDir "D:\SteamLibrary\steamapps\common\Balatro"` (Windows).

## Credits

- Built on [Lovely Injector](https://github.com/ethangreen-dev/lovely-injector), [Steamodded](https://github.com/Steamodded/smods), and [Divvy's Preview (`DV.SIM`)](https://github.com/DivvyCr/Balatro-Preview).
