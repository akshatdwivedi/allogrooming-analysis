"""
Describe behavior in absolute time (seconds) by condition, to put the
model's incidence rate ratios in concrete terms. A large IRR can sit on a
near-zero baseline, so ratios alone overstate how much behavior changed.

Reports, per cohort (and pooled) and condition:
  - cage-level mean +/- SD: each cage's mean across its days, then summarized
    across cages (cage is the unit of replication, as in the GEE model)
  - per-video median, and the share of sham videos with zero behavior
  - optionally (--by-day) the cage-averaged mean for each day

Use on a CSV of equal-length sessions (e.g. the 20-min truncated data from
05_sensitivity_checks.py truncate --cutoff-frames 36000 --on-short-video
exclude, cleaned via 02) so that "seconds per session" is comparable across
videos.

Usage:
    python 06_describe_effects.py combined_t20.csv --by-day
"""
import argparse
from pathlib import Path

import pandas as pd

FPS = 30.0
OUTCOMES = ["allogrooming", "investigation"]


def summarize(df, label):
    print(f"\n--- {label} ---")
    for outcome in OUTCOMES:
        for cond in ["TBI", "sham"]:
            sub = df[df.condition == cond]
            if sub.empty:
                continue
            secs = sub[outcome] / FPS
            cage_means = sub.groupby("cage")[outcome].mean() / FPS
            zero_pct = 100.0 * (sub[outcome] == 0).mean()
            print(f"{outcome:13s} {cond:5s} cages={len(cage_means):2d} videos={len(sub):2d}  "
                  f"cage-level mean={cage_means.mean():6.1f} s (SD {cage_means.std(ddof=1):5.1f})  "
                  f"video median={secs.median():6.1f} s  zero-videos={zero_pct:4.0f}%")


def by_day(df, label):
    print(f"\n--- {label}: cage-averaged mean seconds by day ---")
    for outcome in OUTCOMES:
        table = (df.groupby(["condition", "day"])[outcome].mean() / FPS).unstack("day").round(1)
        print(f"{outcome}:\n{table.to_string()}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("csv", type=Path)
    ap.add_argument("--by-day", action="store_true")
    args = ap.parse_args()

    df = pd.read_csv(args.csv)
    cohorts = sorted(df.cohort.unique()) if "cohort" in df.columns else []
    for cohort in cohorts:
        summarize(df[df.cohort == cohort], f"{cohort} cohort")
    summarize(df, "all cohorts pooled")
    if args.by_day:
        for cohort in cohorts:
            by_day(df[df.cohort == cohort], f"{cohort} cohort")


if __name__ == "__main__":
    main()
