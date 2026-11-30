#!/usr/bin/env python3
"""Deeper look at one harness results file: where runs end, in what shape, and which hands were mis-scored."""
import json, sys
from collections import Counter, defaultdict


def main():
    path = sys.argv[1]
    recs = [json.loads(l) for l in open(path) if l.strip()]
    runs = [r for r in recs if r.get("type") == "run" and r.get("outcome") != "stuck"]
    hands = [r for r in recs if r.get("type") == "hand"]
    n = len(runs)
    if not n:
        print("no runs")
        return
    wins = [r for r in runs if r.get("won")]
    print(f"{n} runs, {len(wins)} wins")
    by_ante = Counter(r["ante"] for r in runs if not r.get("won"))
    print("losses by ante:", dict(sorted(by_ante.items())))
    by_type = Counter(r.get("blind_type") for r in runs if not r.get("won"))
    print("losses by blind type:", dict(by_type))
    boss = Counter(r.get("blind") for r in runs if not r.get("won") and r.get("blind_type") == "Boss")
    print("boss losses:", boss.most_common(12))

    def avg(key, rs=runs):
        return sum(r.get(key, 0) for r in rs) / max(1, len(rs))

    losses = [r for r in runs if not r.get("won")]
    print(f"at death: ${avg('dollars', losses):.1f} cash, {sum(len(r.get('jokers', [])) for r in losses) / max(1, len(losses)):.1f} jokers, "
          f"score reached {100 * sum(min(1, r.get('chips', 0) / max(1, r.get('blind_chips', 1))) for r in losses) / max(1, len(losses)):.0f}% of the blind")
    print(f"per run: {avg('skips'):.1f} skips, {avg('shop_buys'):.1f} buys, {avg('rerolls'):.1f} rerolls, "
          f"{avg('hands'):.1f} hands, {avg('discards'):.1f} discards, {avg('consumables_used'):.1f} consumables used")
    rich = sum(1 for r in losses if r.get("dollars", 0) >= 15)
    print(f"died holding $15+: {rich} of {len(losses)}")
    jc = Counter(j.split("(")[0] for r in losses for j in r.get("jokers", []))
    print("jokers held at death:", jc.most_common(15))

    errs = Counter(e.get("kind") for r in recs if r.get("type") == "run" for e in r.get("errors", []))
    print("errors:", dict(errs))

    bad_fast = [h for h in hands if h.get("fast_bad")]
    bad_adv = [h for h in hands if h.get("adv_bad")]
    print(f"\nmis-scored hands: FastSim {len(bad_fast)}, advisor range {len(bad_adv)}")
    jf = Counter(j.split("(")[0] for h in bad_fast for j in set(h.get("jokers", [])))
    print("jokers present in FastSim misses:", jf.most_common(20))
    print("blinds in FastSim misses:", Counter(h.get("blind") for h in bad_fast).most_common(12))
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    seen = defaultdict(int)
    for h in bad_adv[:limit] + bad_fast:
        key = ",".join(sorted(set(j.split("(")[0] for j in h.get("jokers", []))))
        seen[key] += 1
        if seen[key] > 1 or limit <= 0:
            continue
        limit -= 1
        print(f"  {h.get('blind')} | {h.get('hand_name')} | actual {h['actual']} fast {h.get('fast_min')}-{h.get('fast_max')} adv {h['pred_min']}-{h['pred_max']}"
              f" | {' '.join(h['played'])} | held {' '.join(h['held'])} | {' '.join(h['jokers'])}")


if __name__ == "__main__":
    main()
