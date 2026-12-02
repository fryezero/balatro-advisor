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
| `--parallel N` | Game instances at once. Defaults to the number of fast (non-efficiency) cores |
| `--nice N` | Priority of the instances (default 10, i.e. below your own apps) |
| `--set key=value` | Override an advisor config value for this batch (repeatable) |
| `--advisor DIR` / `--harness-mod DIR` | Use a frozen copy of the advisor / autopilot, to keep a series comparable |
| `--deck NAME` / `--stake N` | Deck and stake (default Red Deck, White Stake) |
| `--trace` | Also log every purchase, consumable use and hand |
| `--keys` | Play through the `[1]` / `[Space]` hotkeys instead of pressing buttons directly (tests the hotkey flow) |
| `--show` | Do not minimise the windows |

A full run takes roughly 5 seconds per instance, so 200 runs take about 4 minutes on 6 cores.

## How it works

- `mod/BalatroAdvisorHarness/` is a Steamodded mod. It calls the advisor's own analysis
  (`BALATRO_ADVISOR.analyze_mode`) at every decision point and presses the matching game buttons.
- Runs are seeded, the advisor's sampling is seeded from the game state, and the autopilot acts only
  when the game is idle, so a given seed and advisor version always produce the same run.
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

Sampling noise is large: with 200 runs the win rate is only known to about ±7 points, and "blinds
passed" to about ±0.5. Treat differences smaller than that as nothing.
