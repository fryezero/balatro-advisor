#!/usr/bin/env python3
"""Automated loss autopsy for Balatro Advisor harness runs.

Usage:
  harness/autopsy.py harness/results/val_new.jsonl
  harness/autopsy.py harness/results/baseline.jsonl harness/results/candidate.jsonl
"""
import json
import sys
from collections import Counter

XMULT_KEYS = {
    "j_card_sharp", "j_photograph", "j_blackboard", "j_duo", "j_trio", "j_family",
    "j_order", "j_tribe", "j_constellation", "j_hologram", "j_steel_joker", "j_glass",
    "j_caino", "j_triboulet", "j_yorick", "j_ramen", "j_acrobat", "j_cavendish",
    "j_stencil", "j_baseball", "j_obelisk", "j_lucky_cat", "j_campfire",
    "j_drivers_license", "j_vampire", "j_madness", "j_hit_the_road", "j_baron",
    "j_ancient", "j_idol", "j_bloodstone", "j_throwback", "j_flower_pot",
    "j_seeing_double", "j_loyalty_card", "j_blueprint", "j_brainstorm",
}

WALL_BOSSES = {"The Wall", "Violet Vessel", "The Flint", "The Needle"}
RULE_BOSSES = {"The Mouth", "The Eye", "The Hook", "The Arm", "The Water", "The Manacle", "The Ox", "The Psychic", "The House", "The Fish", "The Wheel", "The Mark"}
DEBUFF_BOSSES = {"The Plant", "The Club", "The Goad", "The Head", "The Window", "The Pillar", "Verdant Leaf"}


def joker_key(jstr):
    return jstr.split("(")[0]


def count_xmult(run):
    return sum(1 for j in run.get("jokers", []) if joker_key(j) in XMULT_KEYS or "(poly" in j or ",poly" in j)


def load_runs(path):
    runs = []
    with open(path) as f:
        for line in f:
            if not line.strip():
                continue
            d = json.loads(line)
            if d.get("type") == "run" and d.get("outcome") != "stuck":
                runs.append(d)
    return runs


def autopsy(path):
    runs = load_runs(path)
    n = len(runs)
    wins = [r for r in runs if r.get("won")]
    losses = [r for r in runs if not r.get("won")]
    late_losses = [r for r in losses if (r.get("ante") or 0) >= 5]

    buckets = Counter()
    for r in losses:
        ante = r.get("ante") or 1
        blind = r.get("blind") or ""
        btype = r.get("blind_type") or ""
        dollars = r.get("dollars") or 0
        ratio = (r.get("chips") or 0) / max(1, r.get("blind_chips") or 1)
        bought = r.get("bought") or []
        has_dc = any("v_directors_cut" in b or "v_retcon" in b for b in bought)

        if has_dc and btype == "Boss":
            buckets["dc_unrerolled"] += 1
        if dollars >= 20:
            buckets["died_rich_20"] += 1
        if dollars >= 10:
            buckets["died_rich_10"] += 1
        if ante >= 5 and count_xmult(r) == 0:
            buckets["zero_xmult_late"] += 1
        if ante <= 3 and (r.get("skips") or 0) >= 1:
            buckets["early_skip_death"] += 1
        if ratio >= 0.80:
            buckets["close_loss_80"] += 1
        if btype != "Boss":
            buckets["non_boss"] += 1
        elif blind in WALL_BOSSES:
            buckets["boss_wall_flint_needle"] += 1
        elif blind in DEBUFF_BOSSES:
            buckets["boss_debuff"] += 1
        elif blind in RULE_BOSSES:
            buckets["boss_rule"] += 1
        else:
            buckets["boss_other"] += 1

    def avg(fn, rs=runs):
        return sum(fn(r) for r in rs) / max(1, len(rs))

    return {
        "path": path,
        "n": n,
        "wins": len(wins),
        "losses": len(losses),
        "win_pct": 100.0 * len(wins) / max(1, n),
        "avg_blinds": avg(lambda r: len(r.get("blinds") or [])),
        "avg_deck_size": avg(lambda r: r.get("deck_size") or 52),
        "avg_rerolls_all": avg(lambda r: r.get("rerolls") or 0),
        "avg_rerolls_loss": avg(lambda r: r.get("rerolls") or 0, late_losses),
        "avg_xmult_win": avg(count_xmult, wins),
        "avg_xmult_late_loss": avg(count_xmult, late_losses),
        "avg_loss_dollars": avg(lambda r: r.get("dollars") or 0, losses),
        "antes": Counter(r.get("ante") for r in losses),
        "top_blinds": Counter(r.get("blind") for r in losses).most_common(8),
        "buckets": buckets,
        "seeds": {r.get("seed"): r for r in runs if r.get("seed")},
    }


BUCKET_LABELS = [
    ("dc_unrerolled",          "Owned Director's Cut/Retcon, still died on Boss"),
    ("died_rich_20",           "Died holding >= $20 unspent"),
    ("died_rich_10",           "Died holding >= $10 unspent"),
    ("zero_xmult_late",        "Ante 5+ loss with 0 xMult/Copy Jokers"),
    ("early_skip_death",       "Ante 1-3 loss after skipping >= 1 blind"),
    ("close_loss_80",          "Close loss (scored >= 80% of blind target)"),
    ("boss_wall_flint_needle", "Boss: Wall / Vessel / Flint / Needle"),
    ("boss_rule",              "Boss: Mouth / Eye / Hook / Arm / Water / Manacle / Ox"),
    ("boss_debuff",            "Boss: Plant / Suit debuff / Pillar / Leaf"),
    ("non_boss",               "Died on Small or Big Blind"),
]


def print_single(a):
    print(f"=== Loss Autopsy: {a['path']} ===")
    print(f"Runs: {a['n']}  |  Wins: {a['wins']} ({a['win_pct']:.1f}%)  |  Losses: {a['losses']}")
    print(f"Avg blinds passed: {a['avg_blinds']:.2f}  |  Avg deck size: {a['avg_deck_size']:.1f}  |  Avg rerolls: {a['avg_rerolls_all']:.1f} (late losses: {a['avg_rerolls_loss']:.1f})")
    print(f"Avg xMult/Copy: wins={a['avg_xmult_win']:.2f}, late losses={a['avg_xmult_late_loss']:.2f}  |  Avg $ at death: ${a['avg_loss_dollars']:.1f}")
    print("Losses by ante:", dict(sorted(a["antes"].items())))
    print("Top losing blinds:", ", ".join(f"{b} x{c}" for b, c in a["top_blinds"]))
    print("\nLoss failure buckets (a single loss can hit multiple buckets):")
    for key, label in BUCKET_LABELS:
        cnt = a["buckets"][key]
        pct = 100.0 * cnt / max(1, a["losses"])
        print(f"  {cnt:4d} ({pct:4.1f}% of losses)  {label}")


def print_compare(a, b):
    print(f"=== Loss Autopsy Comparison ===")
    print(f"  BASE: {a['path']} ({a['wins']}/{a['n']} = {a['win_pct']:.1f}%)")
    print(f"  NEW : {b['path']} ({b['wins']}/{b['n']} = {b['win_pct']:.1f}%)  [delta: {b['win_pct'] - a['win_pct']:+.1f} pp]")
    shared = set(a["seeds"]).intersection(b["seeds"])
    if shared:
        aw = sum(1 for s in shared if a["seeds"][s].get("won"))
        bw = sum(1 for s in shared if b["seeds"][s].get("won"))
        gained = sum(1 for s in shared if not a["seeds"][s].get("won") and b["seeds"][s].get("won"))
        lost = sum(1 for s in shared if a["seeds"][s].get("won") and not b["seeds"][s].get("won"))
        print(f"  Paired seeds ({len(shared)}): BASE {aw} vs NEW {bw}  (+{gained} won, -{lost} lost, net {gained - lost:+d})")
    print(f"\n  {'Metric':50s} {'BASE':>8s} {'NEW':>8s} {'DELTA':>8s}")
    print(f"  {'-'*50} {'-'*8} {'-'*8} {'-'*8}")
    rows = [
        ("Win rate (%)", a["win_pct"], b["win_pct"]),
        ("Avg blinds passed", a["avg_blinds"], b["avg_blinds"]),
        ("Avg deck size", a["avg_deck_size"], b["avg_deck_size"]),
        ("Avg rerolls (late losses)", a["avg_rerolls_loss"], b["avg_rerolls_loss"]),
        ("Avg $ unspent at death", a["avg_loss_dollars"], b["avg_loss_dollars"]),
    ]
    for lbl, av, bv in rows:
        print(f"  {lbl:50s} {av:8.2f} {bv:8.2f} {bv - av:+8.2f}")
    print(f"\n  {'Loss Bucket (% of all runs)':50s} {'BASE':>8s} {'NEW':>8s} {'DELTA':>8s}")
    print(f"  {'-'*50} {'-'*8} {'-'*8} {'-'*8}")
    for key, label in BUCKET_LABELS:
        ap = 100.0 * a["buckets"][key] / max(1, a["n"])
        bp = 100.0 * b["buckets"][key] / max(1, b["n"])
        print(f"  {label:50s} {ap:7.1f}% {bp:7.1f}% {bp - ap:+7.1f}%")


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    if len(sys.argv) == 2:
        print_single(autopsy(sys.argv[1]))
    else:
        print_compare(autopsy(sys.argv[1]), autopsy(sys.argv[2]))


if __name__ == "__main__":
    main()
