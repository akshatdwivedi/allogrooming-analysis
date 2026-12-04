"""
Per-cage trajectories of naive-mouse allogrooming and social investigation
across the five injury days (manuscript Figure 1). One line per cage, panels
split by condition and behavior, cohort shown by marker shape.

Input is a combined, cleaned CSV with columns cohort, day, cage, condition,
allogrooming, investigation -- e.g. both cohorts run through
`05_sensitivity_checks.py truncate --cutoff-frames 36000 --on-short-video
exclude` and then `02_resolve_duplicates_and_exclude.py`, concatenated.

Usage:
    python plot_cage_trajectories.py combined_t20.csv --out ../results/figures/fig1_cage_trajectories.png
"""
import argparse
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd

BEHAVIORS = ["allogrooming", "investigation"]
CONDITIONS = ["TBI", "sham"]
MARKERS = {"expansion": "o", "pilot": "^"}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("combined_csv", type=Path)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()

    df = pd.read_csv(args.combined_csv)
    cmap = matplotlib.colormaps["tab10"]

    fig, axes = plt.subplots(2, 2, figsize=(14, 8.5), sharex=True)
    for col, behavior in enumerate(BEHAVIORS):
        for row, condition in enumerate(CONDITIONS):
            ax = axes[row, col]
            sub = df[df.condition == condition]
            for i, cage in enumerate(sorted(sub.cage.unique())):
                cdf = sub[sub.cage == cage].sort_values("day")
                cohort = cdf.cohort.iloc[0]
                ax.plot(cdf.day, cdf[behavior] / 30.0, marker=MARKERS[cohort],
                        color=cmap(i % 10), linewidth=1.4, markersize=5,
                        label=f"{'Pilot' if cohort == 'pilot' else 'Exp.'} cage {cage}")
            ax.set_title(f"{condition}: {behavior}")
            ax.set_xticks([1, 2, 3, 4, 5])
            if row == 1:
                ax.set_xlabel("Injury day")
            ax.set_ylabel("Time (s, first 20 min)")
            ax.spines[["top", "right"]].set_visible(False)
            ax.legend(fontsize=7, frameon=False, loc="upper left", bbox_to_anchor=(1.01, 1.0))

    fig.tight_layout()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(args.out, dpi=300)
    print(f"Wrote {args.out}")


if __name__ == "__main__":
    main()
