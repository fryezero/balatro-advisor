# Balatro Advisor

An ultra-fast, zero-stutter in-game Steamodded advisor for **Balatro** that recommends optimal plays, played card order, Joker order, discards, dig-plays, clutch Tarot/Planet/Spectral uses, Shop buy/sell/swap decisions, and picks for all 5 Booster Pack types—without leaving the game.

> **Using an AI coding agent on another computer?** Just point it to this repo:
> *"Install the Balatro Advisor mod from `https://github.com/fryezero/balatro-advisor` and verify it loads."*
> See [AGENTS.md](AGENTS.md) for the agent runbook.

---

## Features

- **Hybrid Native `FastSim` + `DV.SIM` Verification (20–50x Faster):** Compiles flat numeric card/Joker snapshots once per turn (zero `deep_copy` overhead), computes **exact mathematical RNG EV** (Lucky 1/5 & 1/15, Bloodstone 1/2, Misprint, Oops! All 6s, Glass break risk), runs exhaustive play search across all `≤218` subsets, and verifies the top 3 finalists with `DV.SIM` for 100% accuracy (and still works even if `DVPreview` is uninstalled!).
- **Safe-to-Farm Pre-Win Engine:** When your hand already guarantees beating the blind, checks risk-free pre-win farms—free discards (**Burnt Joker**, **Mail-In Rebate**, **Trading Card**, **Purple Seals**, **Faceless**) and safe scaling plays (**DNA**, **Sixth Sense**, **Vagabond**, **Gold Seals**)—while verifying 100% that your remaining cards still beat the blind.
- **Blueprint & Brainstorm Phase Micro-Swapping:** 1-click `[3]` phase swaps to copy **Burglar / Certificate / Marble / Riff-Raff** on Blind Enter, **Burnt Joker / Mail-In** on Discards, **DNA** on First Hand, optimal **Triggers vs xMult** on Scoring, **Mime** on winning hands with Gold/Blue Seals, and **Perkeo** leaving the Shop.
- **Multi-Discard Expectimax & Exact Hypergeometric Out Solver:** 40–60 sample `FastSim` discard simulations + exact hypergeometric multi-discard cumulative probabilities (`discards_left >= 2`) + survival-first `MUST DIG` on fatal final hands.
- **Multi-Consumable Combo Chains, Observatory & Slot Hygiene:** Detects 2-consumable winning chains (`Justice + Chariot`, `Planet + Justice`, etc.), protects **Observatory** `1.5x` Planets, warns when consumable slots are full before Purple/Blue Seals, and times **Hermit / Temperance / Fool**.
- **Shop Reroll Optimizer, Kill-Clock Forecast & Missing-Pillar Brain:** Compares your deck's real average round output against the upcoming Boss (`AHEAD` / `ON PACE` / `BEHIND`), scores Shop Jokers/Packs/Vouchers by missing pillars (Chips / +Mult / xMult / Retriggers / Econ), and tells you **when to reroll** with your exact cash floor (`$25` / `$50` / `$100` / Vagabond / Bull / Bootstraps).
- **All 5 Booster Packs + All 24 Skip Tags + All 28 Boss Blinds:** Full Arcana, Celestial, Spectral, Standard, and Buffoon Pack advisors, Blind Select Tag Skip vs Play + Boss Threat/Reroll advisor, full Boss Blind strategy (The Serpent `+2` hand size, The Ox, The Arm, The Tooth, The Mouth, The Hook, Cerulean Bell, Amber Acorn, Verdant Leaf, Crimson Heart), and 100% fair face-down inference (The Mark / The House / The Wheel / The Fish).
- **Ante 8 Win vs Endless Mode & Instant Calculator Toggle:** Press **`[M]`** to switch **Ante 8 Win** ↔ **Endless High-Score** mode, **`[P]`** to toggle the live score calculator (`DVPreview`) on/off anytime, and configure everything in **Mods → Balatro Advisor → Config**.
- **Zero-Stutter Performance & Never Auto-Spends:** Cooperative async coroutine capped at `2.5 ms/frame`. Every button highlights/orders cards for you so you always click Balatro's native buttons.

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
├── main.lua                 # HUD, hotkeys, Config UI, cooperative async coroutine runner
├── fast_sim.lua             # Zero-allocation native LuaJIT scorer with exact RNG EV
├── advisor_engine.lua       # Hybrid FastSim+DV.SIM engine, Safe-to-Farm, BP Micro, Expectimax & Bosses
├── blind_advisor.lua        # Blind Select Skip Tag vs Play, Boss Threat/Reroll & Blind-Enter BP Micro
├── consumable_advisor.lua   # 1 & 2-card Consumable combos, Observatory protection & slot hygiene
├── shop_advisor.lua         # Shop Reroll optimizer, Kill-Clock forecast, Missing-Pillar & Buffoon Pack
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
  Balatro Advisor v3.0 loaded (FastSim + Safe-Farm + BP Micro + Kill Clock + Bosses + Tags + All Packs)!
  ```
- **macOS didn't load mods when launched from Steam:** On macOS, always launch via **`~/Applications/Balatro Modded.app`** (or `run_lovely_macos.sh`), because Steam's macOS launch strips `DYLD_INSERT_LIBRARIES`.
- **Crash when starting a run (`engine/ui.lua:574: attempt to index field 'T' (a nil value)`):** Re-run the installer or apply `patches/smods-utils-nil-hole.patch` to `Mods/smods/src/utils.lua`.
- **Custom Steam Library path:** Pass `--game-dir "/path/to/Balatro"` (macOS/Linux) or `-GameDir "D:\SteamLibrary\steamapps\common\Balatro"` (Windows).

## Credits

- Built on [Lovely Injector](https://github.com/ethangreen-dev/lovely-injector), [Steamodded](https://github.com/Steamodded/smods), and [Divvy's Preview (`DV.SIM`)](https://github.com/DivvyCr/Balatro-Preview).
