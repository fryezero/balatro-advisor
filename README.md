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
- **Endless, Gold Stake & Multi-Deck Intelligence (v5.0.0):**
  - **Auto-Endless Record Engine (`Engine.is_endless_mode()`):** automatically activates full Endless Mode the instant Ante 8 is won (no manual config toggle required), with gated `endless_ready` progression so Antes 1–6 stay rock-solid while Antes 7–16 pivot cleanly out of bounded linear xMults/flats into exponential cores (`Baron+Mime`, `Triboulet/Idol/Photo+Chad+Sock+Dusk`, `Blueprint`/`Brainstorm`), stop late `Hologram` Standard-Pack deck bloat, upgrade cheap enhancements into `Steel`/`Glass` on Red Seal Kings/Faces, protect `The Serpent` while rerolling `The Plant`/`The Psychic` with `Retcon`, and snipe `Negative` tags with stacked Anaglyph Double Tags.
  - **Combat Solver, Determinism & Boss Mastery:** deterministic tie-breaking across all modules; multi-hand non-winning tactical scoring (`Card Sharp` repeatable unlock, permanent scaling/cash triggers, `Glass`/`Steel`/`Blue Seal` conservation); live final-hand `Dusk`/`Acrobat` modeling; explicit `Blackboard` 3x red-clearing, `Half Joker`, `Flush House`, and `Straight Flush` candidates in `ultra_fast` mode; build-aware discard candidate ordering; `The Mouth` Hand-1 discard lock-in fix; `Castle` Baron-King/Steel protection; `Trading Card + Canio` & `Hanged Man + Canio` face-card feeding; `FastSim` forward `Mystic Summit` modeling; and `Death + Enhancement` + 12x `Cryptid` consumable bursts.
  - **Gold Stake & Hard-Deck Economy Overhaul:** `$25` interest sprint with survival exemptions, Perishable forward-projection fix & high-stake xMult pivot relaxation, Rental xMult/copy carry exemption & safe `sell_alerts` carry protection, Eternal zero-score trap rejection, Negative-Joker `SWAP` slot guard, Black Deck Ante 1 survival guards, anti-hijack single-hand Planet profiling, Suit-Tarot Boss-debuff protection, and Big Blind lethal-Boss skip gating.
  - **Exact Multi-Copy AM-GM Joker Ordering:** solves optimal copy splits across 1–6+ `Blueprint`/`Brainstorm` copies on 6–15+ Joker boards (up to `3,325x` higher score) with `naneinf` / `1e15+` numeric safety, plus `Invisible Joker` pre-pop weak-Joker selling, `Perkeo` tray hygiene, active `Campfire` / `Ceremonial Dagger` mechanics, Hand-1 `DNA+BP` expansion, and deep `Hanged Man` deck-fixing.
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

| Version | All 15 Decks Paired (`150` runs) | All 15 Decks 20/deck (`300` runs) | Black Deck (paired) | 100% (10/10) Decks (paired) |
|---|---|---|---|---|
| v3.1.0 | 74.0% (111/150, 21.4b) | — | 30% | Abandoned |
| v3.2.0 | 82.7% (124/150, 22.2b) | 73.7% (221/300, 0 errors) | 40% | Red, Blue, Yellow, Abandoned |
| v4.0.0 | 81.3% (122/150, 22.2b) | — | 40% (`avgA 6.10`) | Red, Blue, Painted |
| **v5.0.0** | **85.3% (128/150, medBH 104.2K, 0.052% FastSim mismatch)** | — | **90% (`avgA 7.80`, +50 pts!)** | **Blue, Abandoned, Checkered** (6 more at 90%!) |

- **v5.0.0 vs v4.0.0 Strict Unseen Held-Out Benchmarks (100% fresh seeds never used during tuning, 0 errors, 0 stuck):**

| Unseen Held-Out Suite | Seeds | v4.0.0 Baseline | **v5.0.0** | Delta |
|---|---|---|---|---|
| **Red Deck White Stake** | `ADV8501..8540` (40) | `77.5%` (31/40), `>=1M: 1`, max `1.48M` | **`85.0%` (34/40), `>=1M: 4`, max `2.47M`** | **+7.5 pts WR, 4x >=1M** |
| **Black Deck White Stake** | `ADV8601..8630` (30) | `53.3%`, `avgA 6.30`, `18.0b`, med `43.7K` | **`53.3%`, `avgA 6.93`, `20.1b`, med `58.6K`** | **+0.63 Ante, +2.1b, +34% medBH** |
| **Red Deck Gold Stake (S8)** | `ADV9001..9030` (30) | `0.0%` (0/30), `avgA 3.80` | **`3.3%` (1/30), `avgA 3.80`, `0.0%` mismatch** *(4/60 = 6.7% combined vs 0/60 v4!)* | **+6.7 pts combined** |
| **Yellow Deck Gold Stake (S8)** | `ADV9101..9120` (20) | `avgA 4.30`, `11.2b`, med `9.9K`, max `443K` | **`avgA 4.40`, `11.7b`, med `12.7K`, max `751K`** | **+28% medBH, +70% maxBH** |
| **Plasma Endless** | `ADV5001..5020` (20) | `75%` (15/20), `avgA 8.90`, `>=1B: 2`, max `7.27T` | **`80%` (16/20), `avgA 9.75`, `>=1B: 3`, max `3.70e15` (3.70 Quadrillion!)** | **+5 pts, +0.85 Ante, 509x maxBH** |
| **Anaglyph Endless (EM)** | `ADV5001..5020` (20) | `80%` (16/20), `avgA 9.55`, max `11.0T` | **`85%` (17/20), `avgA 9.70`, max `14.57T` (`1.46e13`)** | **+5 pts, +33% maxBH** |
| **Red Endless** | `ADV5001..5020` (20) | `70%` (14/20), `avgA 7.95`, med `156K`, max `25.4M` | **`75%` (15/20), `avgA 8.75`, med `437K`, max `120.3M`** | **+5 pts, +0.80 Ante, 2.8x medBH** |
| **Ghost Endless** | `ADV5001..5020` (20) | `75%` (15/20), `avgA 8.90`, med `139K`, `>=1M: 7` | **`75%` (15/20), `avgA 9.00`, med `738K`, `>=1M: 9`** | **5.3x medBH, 0.0% mismatch** |
| **Endless Paired (`ADV4001..4020`)** | 4 decks (80 runs) | Red `70%` / Ana `70%` (max `196M`) / Plasma `70%` / Painted `60%` | **Red `95%` (`2.17M` med) / Ana `90%` (`124.1B` max!) / Plasma `80%` (`3.05M` med) / Painted `75%`** | **+10 to +25 pts across all 4 decks** |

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
| **In Run** | `[A]` | Toggle **Auto Play** ON/OFF (game plays itself guided by the advisor; auto-pauses on Ante 8 Win / Game Over) |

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

### iOS (iPhone / iPad `.ipa` Sideload + Two-Way Mac Steam Save Sync)
Build a standalone sideloadable `.ipa` with Balatro Advisor v5.0.0 embedded directly inside `game.love` (no jailbreak, no Lovely/SMODS dylib needed; includes touch-native double-tap-to-confirm buttons and a tappable `Ante8` / `Endless` mode toggle):
```bash
python3 ./scripts/build_ios_ipa.py --out ./Balatro-Advisor.ipa
```
To share your **Steam save** between Mac and iPhone over local Wi-Fi (automatic two-way sync on launch, app resume, and save, with rolling backups in `SyncBackups/`):
```bash
# 1. Install & start the lightweight macOS background sync daemon (auto-generates a local token)
python3 ./scripts/save_sync_server.py --install-launchagent

# 2. Build the IPA pre-seeded with your current Steam save + LAN sync config
python3 ./scripts/build_ios_ipa.py \
  --out ./Balatro-Advisor.ipa \
  --seed-save "$HOME/Library/Application Support/Balatro" \
  --sync-config "$HOME/.config/balatro-advisor-sync/config.json"
```
Then sideload `Balatro-Advisor.ipa` onto your iPhone/iPad with **Sideloadly**, **AltStore**, **SideStore**, **LiveContainer**, **Feather**, or **ESign**, and tap **Allow** on the iOS Local Network prompt. Close Balatro on Mac before syncing progress from iPhone so Steam Cloud stays cleanly in sync.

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
├── auto_play.lua            # [A] / Auto Play toggle: autonomous play controller with Cash Out & safety guards
├── save_sync.lua            # Optional background two-way LAN Steam save sync & pre-seed importer (iOS)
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
├── create_macos_launcher.sh # Builds ~/Applications/Balatro Modded.app
├── build_ios_ipa.py         # Builds sideloadable standalone iOS .ipa from Steam Balatro.love
└── save_sync_server.py      # Lightweight LAN two-way Steam save sync server (macOS LaunchAgent)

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
