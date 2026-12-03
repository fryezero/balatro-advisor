# Advisor harness

A dev-only autopilot that plays full seeded runs by doing exactly what the advisor recommends, then
reports how the runs went. It answers two questions that reading the code cannot:

- **Does a change make the advisor play better?** Win rate and blinds passed over a few hundred runs.
- **Is the scoring right?** Every hand's predicted score is compared with what the game actually scored.

macOS only for now.

## Safety

Each game instance runs with `HOME` pointed at a throwaway sandbox folder, so it has its own saves,
profile, mods and logs. Your real `~/Library/Application Support/Balatro` is only read (to copy
Steamodded, Divvy's Preview and your unlocks into the sandbox). Steam is never initialised inside the
sandbox, so runs cannot touch achievements, stats or cloud saves. The autopilot mod does nothing
unless `BALATRO_HARNESS_CONFIG` is set, and it is never installed into your real Mods folder.

## Running it

```bash
harness/run.sh --runs 200 --label baseline
harness/run.sh --runs 200 --label candidate --set save_weight=8     # try an advisor setting
harness/summarize.py harness/results/baseline.jsonl harness/results/candidate.jsonl
harness/analyze.py harness/results/candidate.jsonl 20                # where runs end, mis-scored hands
```

Useful options:

| Option | Meaning |
|---|---|
| `--runs N` / `--start K` | Play seeds `ADV000K` .. (same seeds every time, so runs are comparable) |
| `--seeds A,B,..` | Play exactly these seeds (e.g. the ones a version lost, to check a fix) |
| `--parallel N` | Game instances at once. Defaults to the number of fast (non-efficiency) cores |
| `--nice N` | Priority of the instances (default 10, i.e. below your own apps) |
| `--set key=value` | Override an advisor config value for this batch (repeatable) |
| `--advisor DIR` / `--harness-mod DIR` | Use a frozen copy of the advisor / autopilot, to keep a series comparable |
| `--deck NAME` / `--stake N` | Deck and stake (default Red Deck, White Stake) |
| `--trace` | Also log every shop decision (with the options weighed), purchase, pack pick, consumable use, Blind Select decision, discard and hand |
| `--keys` | Play through the `[1]` / `[Space]` hotkeys instead of pressing buttons directly (tests the hotkey flow) |
| `--show` | Do not minimise the windows |

A full run takes roughly 5 seconds per instance, so 200 runs take about 4 minutes on 6 cores.

## How it works

- `mod/BalatroAdvisorHarness/` is a Steamodded mod. It calls the advisor's own analysis
  (`BALATRO_ADVISOR.analyze_mode`) at every decision point and presses the matching game buttons.
- Runs are seeded and the advisor's sampling is seeded from the game state. Replays are close but not
  exact: replaying the same seeds with the same advisor changed the run on 5 of 6 seeds tested, so
  "paired" comparisons carry extra noise and small differences need a second seed range to believe.
- Drawing is skipped and the event queue is stepped several times per game update, which is where
  most of the speed comes from. Results are identical to stepping normally.
- Instances share one seed queue, so fast instances pick up the slack of slow ones.

## Reading the results

`summarize.py` prints, per file: win rate with a 95% interval, average ante, average blinds passed
(24 means the ante-8 boss was beaten), where the losses happened, and how often the game's score fell
outside the advisor's predicted range. Given two files it also compares them seed by seed.

`autopsy.py` buckets every loss automatically (`dc_unrerolled`, `died_rich_20`, `zero_xmult_late`,
`early_skip_death`, `close_loss_80`, boss categories) and supports two-file before/after comparisons:
```bash
python3 harness/autopsy.py harness/results/val_new.jsonl harness/results/my-change.jsonl
```

`matrix.sh` runs a low-CPU multi-stake / multi-deck benchmark matrix (Red White, Red Gold, Plasma
White, Black White) and prints a combined summary + autopsy:
```bash
harness/matrix.sh --runs 12 --parallel 3 --label my-change
```

`all_decks.sh` benchmarks all 15 vanilla decks (plus optional Red Gold Stake) in one command:
```bash
harness/all_decks.sh --runs 20 --parallel 4 --nice 15 --label my-change --start 2001
```

Each run record also lists the final Jokers, hand levels and play counts (`hand_levels`), enhanced and sealed
cards in the deck (`deck_mods`), consumables still held (`held`), and a snapshot at every blind with the
advisor's own chance-to-clear estimates (`timeline`), which is how the estimate's calibration is checked.

Sampling noise is large: with 200 runs the win rate is only known to about ±7 points, and "blinds
passed" to about ±0.5. Treat differences smaller than that as nothing.

Tune on one seed range and confirm on another. On 2026-12-02 a series of changes that each looked a
little better on `ADV1001..1400` (together +4.5 points) came out at -1.3 ± 1.6 points on 700 fresh seeds
(`ADV6001..6400`, `ADV8001..8300`): small per-step gains picked from many experiments are mostly noise.

## Experiment switches

These advisor settings are off by default and can be turned on for a batch with `--set name=true`.
Each was measured with 400 paired runs (Red Deck, White Stake); none beat the defaults on fresh seeds.

| Switch | What it does | Measured |
|---|---|---|
| `swap_by_removal` | Rank Jokers to sell by what selling costs now (score + long-term value), not long-term value alone | +2.2 pts on tuning seeds; part of the bundle that was neutral on fresh seeds |
| `weak_voucher_guard`, `survival_strat`, `preboss_swap_guard` | No Voucher with 0-1 Jokers early; long-term value scaled by boss-clear chance; no pre-Boss swap that lowers score | +1.0 pts on tuning seeds (fewer early losses); neutral on fresh seeds |
| `slot_fill` | With 2+ empty Joker slots early, lower the buy bar and reroll for Jokers | +0.5 pts on tuning seeds |
| `excess_cash` | Spend cash above $25 on rerolls unless the run is comfortably ahead | neutral |
| `fatal_rank_v2` | Rank last-hand discards by win chance instead of a compounded estimate | neutral |
| `banner_after` | Score post-discard hands with one discard fewer (Banner, Mystic Summit) | not measured alone |
| `future_ev` | Expected values for Card Sharp, Acrobat, Loyalty Card and a mid-round deck count for Blue Joker in forward estimates | neutral on tuning seeds, about -3 pts on fresh seeds (buys far more Acrobat / Loyalty Card) |
| `planet_sim` | Pick Celestial pack Planets by simulated score gain | -2.2 pts |
| `xmult_hunt` | Reroll down to $15 while short of two xMult Jokers in antes 3-6 | -5.0 pts |
| `stable_shop_seed` | Same sample hands for every decision in one shop visit | not measured |
| `clear_calib=1.4` | Scale Boss targets down to correct the estimate's pessimism | -4.5 pts (runs died rich) |
| `bench_samples=16`, `shop_outlook_samples=28` | More samples in the shop model | -3.8 pts and 50% slower |
| `all_in=false` | Never spend down before a likely-lethal Boss | -1.2 pts |
| `strat_scale=0.7` | Trust the simulation more than the static Joker values | -2.2 pts |
