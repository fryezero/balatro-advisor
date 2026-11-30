#!/usr/bin/env python3
"""Summarise harness result files. With two files, also compares them seed by seed."""
import json, math, sys
from collections import Counter


def load(path):
    runs, hands, other = [], [], []
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except ValueError:
                continue
            (runs if rec.get("type") == "run" else hands if rec.get("type") == "hand" else other).append(rec)
    return runs, hands, other


def wilson(k, n, z=1.96):
    if n == 0:
        return 0.0, 0.0
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return max(0.0, c - h), min(1.0, c + h)


def progress(r):
    """Blinds cleared or skipped before the run ended (24 = beat the ante-8 boss)."""
    if "progress" in r:
        return r["progress"]
    return 24 if r.get("won") else max(0, r.get("round", 1) - 1)


def summarise(path):
    runs, hands, other = load(path)
    played = [r for r in runs if r.get("outcome") != "stuck"]
    n = len(played)
    label = runs[0].get("label") if runs else path
    print(f"== {label}  ({path})")
    if not runs:
        print("   no completed runs")
        return {}
    wins = sum(1 for r in played if r.get("won"))
    lo, hi = wilson(wins, n)
    print(f"   runs {n}   wins {wins} ({100 * wins / max(1, n):.1f}%, 95% CI {100 * lo:.0f}-{100 * hi:.0f}%)"
          f"   stuck {len(runs) - n}")
    if n:
        antes = [r.get("ante", 0) for r in played]
        prog = [progress(r) for r in played]
        print(f"   avg ante reached {sum(antes) / n:.2f}   avg blinds passed {sum(prog) / n:.2f} of 24")
        died = Counter(f"ante {r.get('ante')} {r.get('blind') or '?'}" for r in played if not r.get("won"))
        if died:
            print("   losses by blind: " + ", ".join(f"{k} x{v}" for k, v in died.most_common(8)))
        secs = [r.get("seconds", 0) for r in played]
        print(f"   {sum(secs) / n:.0f}s per run")
    total_hands = sum(r.get("hands", 0) for r in runs)
    adv = sum(r.get("adv_mismatch", 0) for r in runs)
    fast = sum(r.get("fast_mismatch", 0) for r in runs)
    if total_hands:
        print(f"   hands {total_hands}   score outside advisor's range {adv} ({100 * adv / total_hands:.1f}%)"
              f"   outside FastSim's range {fast} ({100 * fast / total_hands:.1f}%)")
    errs = Counter(e.get("kind") for r in runs for e in r.get("errors", []))
    if errs:
        print("   errors: " + ", ".join(f"{k} x{v}" for k, v in errs.most_common()))
    return {r["seed"]: r for r in played}


def main():
    paths = sys.argv[1:]
    if not paths:
        print(__doc__)
        return 1
    by_seed = [summarise(p) for p in paths]
    if len(by_seed) == 2 and by_seed[0] and by_seed[1]:
        a, b = by_seed
        common = sorted(set(a) & set(b))
        if common:
            diffs = [progress(b[s]) - progress(a[s]) for s in common]
            mean = sum(diffs) / len(diffs)
            sd = math.sqrt(sum((d - mean) ** 2 for d in diffs) / max(1, len(diffs) - 1))
            se = sd / math.sqrt(len(diffs))
            better = sum(1 for d in diffs if d > 0)
            worse = sum(1 for d in diffs if d < 0)
            wa = sum(1 for s in common if a[s].get("won"))
            wb = sum(1 for s in common if b[s].get("won"))
            print(f"== paired on {len(common)} seeds (second minus first)")
            print(f"   wins {wa} -> {wb}   blinds passed {mean:+.2f} per run (standard error {se:.2f})"
                  f"   better on {better}, worse on {worse}, same on {len(common) - better - worse}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
