# Balatro Advisor

An ultra-fast, zero-stutter in-game Steamodded advisor for **Balatro** that recommends optimal plays, played card order, Joker order, discards, dig-plays, clutch Tarot/Planet/Spectral uses, Shop buy/sell/swap decisions, and picks for all 5 Booster Pack types—without leaving the game.

> **Using an AI coding agent on another computer?** Just point it to this repo:
> *"Install the Balatro Advisor mod from `https://github.com/fryezero/balatro-advisor` and verify it loads."*
> See [AGENTS.md](AGENTS.md) for the agent runbook.

---

## Features

- **Best Play & Exact Score Simulation:** Uses Divvy's Preview (`DV.SIM`) to evaluate poker hands, exact Joker synergies (Blueprint, Brainstorm, Baron, Mime, Hanging Chad, Photograph, Steel/Glass/Red Seal, Boss Blinds, etc.), and conservation of Glass/scaling Jokers.
- **Auto Card Order & Joker Order:** Detects when reordering played cards (Hanging Chad, Photograph, etc.) or Jokers (Blueprint, Brainstorm, `+Mult` before `xMult`) increases score, with 1-click sorting.
- **Fair Monte Carlo Discard & Survival-First Final Hand:** Evaluates discards against the actual remaining deck (no deck peeking). On your final hand when playing now loses 100% of the time, automatically switches to survival-first (`MUST DIG`) to maximize win probability & ceiling score.
- **Play-as-Discard ("DIG PLAY"):** Recommends throwing junk cards as a hand when out of discards (or protecting Delayed Gratification / Green Joker / Banner) if digging improves 2-hand EV.
- **Consumable Lifesaver:** Checks held Tarots, Planets, and Spectrals during hand selection—recommends `USE` when a consumable saves your run or wins the blind, auto-highlighting target cards (and auto-ordering **Death** `[victim]` LEFT of `[source]`).
- **Shop Buy / Sell / Swap Advisor:** Evaluates Shop **Jokers**, **Booster Packs**, **Vouchers**, **Planets**, and **Tarots** on a unified value scale accounting for `$` cost, `$5` interest breakpoints, Joker swaps, and sell recommendations.
- **All 5 Booster Pack Opening Advisors:**
  - **Arcana & Spectral Packs:** Scores every Tarot/Spectral, warns/skips dangerous Spectrals (Ankh/Hex with multiple non-Eternal Jokers, Wraith when rich), highlights hand targets, and aligns Death LEFT/RIGHT.
  - **Celestial Packs:** Picks Black Hole or your highest-priority build hand with exact `Lv` / `Chips` / `Mult` preview (or skips for Red Card).
  - **Standard Packs:** Scores Seals, Editions, Enhancements, and build synergies; recommends Skip on plain deck-bloat cards (unless holding Hologram).
  - **Buffoon Packs:** Exact score simulation + Joker swap analysis.
- **Skip Tag & Blind Select Advisor:** Evaluates every Skip Tag (Investment, Negative, Economy, Orbital exact hand, Boss reroll, Double Tag multiplier, Throwback, etc.) against the real opportunity cost of skipping a shop, interest, econ Jokers, and scaling Jokers—and warns when an upcoming Boss Blind counters your build (advising Director's Cut / Retcon reroll).
- **Full Boss Blind Strategy:** Actively plays around all 28 Boss Blinds—including The Serpent (discard 1 -> draw 3 = +2 hand size!), The Ox (saves cash by avoiding your most-played hand), The Arm (protects hand levels), The Tooth (minimal cards played), The Mouth, The Hook, Cerulean Bell, Amber Acorn, Verdant Leaf (detects selling weakest Joker to un-debuff cards), Crimson Heart, and 100% fair face-down inference on The Mark / The House / The Wheel / The Fish.
- **Zero-Stutter Performance:** Cooperative async coroutine capped at `2.5 ms/frame` with 10 Hz state polling.
- **Never Auto-Spends:** Every button highlights/orders cards for you so you always click Balatro's native `PLAY`, `DISCARD`, `BUY`, `SELL`, or `USE` button yourself.

---

## Controls & Hotkeys

| Context | Key / Button | Action |
|---|---|---|
| **Hand Selection** | `[1]` | Highlight **Best Play** (+ auto-order played cards if helpful) |
| **Hand Selection** | `[2]` | Highlight **Best Discard** (or **Dig Play** junk cards) |
| **Hand Selection** | `[3]` | **Sort Jokers** into optimal order |
| **Hand Selection** | `[4]` | **Prep Consumable** (highlight targets + align Death + focus Tarot/Planet) |
| **Shop / Buffoon Pack** | `[1]` | **Focus Buy / Pick** (Jokers, Packs, Vouchers, or Consumables) |
| **Shop / Buffoon Pack** | `[2]` | **Focus Sell** (recommended Joker to sell/swap) |
| **Shop / Buffoon Pack** | `[3]` | **Sort Jokers** |
| **Arcana / Celestial / Spectral / Standard Pack** | `[1]` | **Prep Targets & Focus Card** (aligns Death LEFT/RIGHT) |
| **Any Mode** | `[H]` | Collapse / expand the advisor panel |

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
├── main.lua                 # HUD, hotkeys, cooperative async coroutine runner
├── advisor_engine.lua       # Hand, card-order, Joker-order, Boss Blind, discard & dig-play engine
├── blind_advisor.lua        # Blind Select Skip Tag vs Play & Boss Threat/Reroll advisor
├── consumable_advisor.lua   # In-round Tarot / Planet / Spectral lifesaver
├── shop_advisor.lua         # Shop Jokers, Packs, Vouchers, Tarots/Planets & Buffoon Pack
└── pack_advisor.lua         # Arcana, Celestial, Spectral & Standard Pack opening advisor

scripts/
├── install.sh               # macOS & Linux/Steam Deck one-command installer
├── install.ps1              # Windows one-command installer (no Python needed)
├── patch_smods.py           # Idempotent Steamodded utils.lua crash fix + achievements config
└── create_macos_launcher.sh # Builds ~/Applications/Balatro Modded.app

patches/
└── smods-utils-nil-hole.patch
```

---

## Troubleshooting

- **Verify the mod loaded:** Open the newest log in `<Mods>/lovely/log/` and look for:
  ```text
  Balatro Advisor v2.6 loaded (Hand + Boss Blinds + Tags + Consumables + Shop + All Packs)!
  ```
- **macOS didn't load mods when launched from Steam:** On macOS, always launch via **`~/Applications/Balatro Modded.app`** (or `run_lovely_macos.sh`), because Steam's macOS launch strips `DYLD_INSERT_LIBRARIES`.
- **Crash when starting a run (`engine/ui.lua:574: attempt to index field 'T' (a nil value)`):** Re-run the installer or apply `patches/smods-utils-nil-hole.patch` to `Mods/smods/src/utils.lua`.
- **Custom Steam Library path:** Pass `--game-dir "/path/to/Balatro"` (macOS/Linux) or `-GameDir "D:\SteamLibrary\steamapps\common\Balatro"` (Windows).

## Credits

- Built on [Lovely Injector](https://github.com/ethangreen-dev/lovely-injector), [Steamodded](https://github.com/Steamodded/smods), and [Divvy's Preview (`DV.SIM`)](https://github.com/DivvyCr/Balatro-Preview).
