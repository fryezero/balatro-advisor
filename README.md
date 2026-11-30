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
- **Blueprint & Brainstorm phase swaps,** Joker ordering (it keeps Ceremonial Dagger away from Jokers you want to keep), played-card ordering, all 5 Booster Pack types, all Skip Tags and all Boss Blinds.
- **Ante 8 Win vs Endless Mode & calculator toggle:** **`[M]`** switches strategy mode, **`[P]`** toggles the live score preview (`DVPreview`), and everything is configurable in **Mods → Balatro Advisor → Config**.
- **No stutter, never spends for you.** Analysis runs in slices of `2.5 ms` per frame, and every button only highlights or orders cards: you always click Balatro's own buttons.

### How good is it?

Measured with the autopilot harness in [`harness/`](harness/README.md), which plays full seeded runs doing exactly what the advisor says (Red Deck, White Stake, 400 runs per version, same seeds):

| Version | Runs won | Blinds passed (of 24) | Hands mis-scored by FastSim |
|---|---|---|---|
| v3.0.0 | 44.5% (178 of 400) | 18.2 | 10.2% |
| **v3.1.0** | **70.5% (282 of 400)** | **21.2** | **under 0.1%** |

Those 400 seeds were not used while developing v3.1. On the 200 seeds that were, the result is the same (71% vs 42%). With 400 runs the win rate is known to about ±5 points.

Following the advisor is not a guaranteed win, and these numbers are for an autopilot that plays every recommendation blindly.

---

## Controls & Hotkeys

| Context | Key / Button | Action |
|---|---|---|
| **Hand Selection** | `[1]` | Highlight **Best Play / Win Now** (+ auto-order played cards if helpful) |
| **Hand Selection** | `[2]` | Highlight **Best Discard**, **Safe Farm**, or **Dig Play** |
| **Hand / Shop / Blind Select** | `[3]` | **Sort Jokers** or **Blueprint/Brainstorm Phase Micro Swap** |
| **Hand Selection** | `[4]` | **Prep Consumable** (highlight targets + align Death + focus Tarot/Planet) |
| **Shop / Buffoon Pack** | `[1]` | **Focus Buy / Pick** (Jokers, Packs, Vouchers, or Consumables) |
| **Shop / Buffoon Pack** | `[2]` | **Focus Sell** (recommended Joker to sell/swap) |
| **Arcana / Celestial / Spectral / Standard Pack** | `[1]` | **Prep Targets & Focus Card** (aligns Death LEFT/RIGHT) |
| **Any Mode** | `[H]` | Collapse / expand the advisor panel |
| **Any Mode** | `[P]` | Toggle live score preview calculator (`DVPreview`) ON/OFF |
| **Any Mode** | `[M]` | Toggle **Ante 8 Win** ↔ **Endless High-Score** strategy mode |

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
  Balatro Advisor v3.1 loaded (FastSim scoring + round solver + boss-clear shop model)!
  ```
- **macOS didn't load mods when launched from Steam:** On macOS, always launch via **`~/Applications/Balatro Modded.app`** (or `run_lovely_macos.sh`), because Steam's macOS launch strips `DYLD_INSERT_LIBRARIES`.
- **Crash when starting a run (`engine/ui.lua:574: attempt to index field 'T' (a nil value)`):** Re-run the installer or apply `patches/smods-utils-nil-hole.patch` to `Mods/smods/src/utils.lua`.
- **Custom Steam Library path:** Pass `--game-dir "/path/to/Balatro"` (macOS/Linux) or `-GameDir "D:\SteamLibrary\steamapps\common\Balatro"` (Windows).

## Credits

- Built on [Lovely Injector](https://github.com/ethangreen-dev/lovely-injector), [Steamodded](https://github.com/Steamodded/smods), and [Divvy's Preview (`DV.SIM`)](https://github.com/DivvyCr/Balatro-Preview).
