#!/usr/bin/env python3
"""How well does the advisor's "chance to clear the Boss" estimate match what happened?

Reads one or more result files and compares the estimate logged on entering each Boss Blind with
whether the Boss was beaten. Also scores the same estimate made against easier targets (the target
divided by 1.25, 1.5 and 2), to show whether the model is systematically pessimistic.
"""
import json, sys
from collections import defaultdict


def main():
    rows = []
    for path in sys.argv[1:]:
        for line in open(path):
            if '"type":"run"' not in line:
                continue
            r = json.loads(line)
            tl = r.get("timeline", [])
            for i, t in enumerate(tl):
                if t.get("b") == "Bo" and t.get("bp") is not None:
                    cleared = (i < len(tl) - 1) or r.get("won", False)
                    rows.append((t["bp"], t.get("curve") or [], 1 if cleared else 0, t.get("a")))
    if not rows:
        print("no boss estimates found")
        return
    print(f"{len(rows)} boss fights, {sum(r[2] for r in rows)} cleared ({100 * sum(r[2] for r in rows) / len(rows):.0f}%)")
    buckets = defaultdict(lambda: [0, 0])
    for p, _, y, _ in rows:
        b = min(9, int(p * 10))
        buckets[b][0] += 1
        buckets[b][1] += y
    print("estimate   fights  actually cleared")
    for b in sorted(buckets):
        n, y = buckets[b]
        print(f"  {b * 10:3d}-{b * 10 + 10:3d}%   {n:5d}   {100 * y / n:5.0f}%")

    def brier(get):
        vals = [(get(r), r[2]) for r in rows if get(r) is not None]
        return sum((p - y) ** 2 for p, y in vals) / max(1, len(vals)), len(vals)

    print("mean squared error of the estimate (lower is better):")
    b, n = brier(lambda r: r[0])
    print(f"  as is                  {b:.4f}  (n={n})")
    for i, name in enumerate(("target / 1.25", "target / 1.5 ", "target / 2   ")):
        b, n = brier(lambda r, i=i: r[1][i] if len(r[1]) > i else None)
        if n:
            print(f"  against {name}  {b:.4f}  (n={n})")


if __name__ == "__main__":
    main()
