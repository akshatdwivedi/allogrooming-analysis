#!/usr/bin/env bash
# End-to-end pipeline: raw .mat files -> parsed metrics -> cleaned/excluded
# -> Winsorized -> modeled. This is the single source of truth for how the
# reported numbers are produced; if a step here doesn't match a step
# described in the paper's Methods section, one of the two is wrong.
#
# Usage:
#   EXPANSION_RAW=/path/to/expansion/mat/files \
#   PILOT_RAW=/path/to/pilot/mat/files \
#   scripts/run_pipeline.sh
set -euo pipefail

: "${EXPANSION_RAW:?Set EXPANSION_RAW to the expansion cohort's raw .mat directory}"
: "${PILOT_RAW:?Set PILOT_RAW to the pilot cohort's raw .mat directory}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
DATA="$REPO_ROOT/data"
mkdir -p "$DATA/interim" "$DATA/processed" "$REPO_ROOT/results/tables"

echo "=== 1. Parse raw annotations ==="
python3 "$SCRIPT_DIR/01_parse_annotations.py" "$EXPANSION_RAW" \
    --out "$DATA/interim/expansion_metrics.csv" --bouts-out "$DATA/interim/expansion_bouts.csv"
python3 "$SCRIPT_DIR/01_parse_annotations.py" "$PILOT_RAW" \
    --out "$DATA/interim/pilot_metrics.csv" --bouts-out "$DATA/interim/pilot_bouts.csv"

echo "=== 2. Resolve duplicates and apply exclusions ==="
# Neither cohort's raw data has TBI/sham subfolders, so 01_parse_annotations.py
# cannot infer `condition` for either one -- both need --condition-map
# (verified against the expansion cohort's real raw data; an earlier version
# of this pipeline incorrectly assumed only the pilot cohort needed this).
python3 "$SCRIPT_DIR/02_resolve_duplicates_and_exclude.py" "$DATA/interim/expansion_metrics_by_file.csv" \
    --cohort expansion --exclusions "$DATA/exclusions.csv" --condition-map "$DATA/expansion_condition_map.json" \
    --out "$DATA/processed/expansion_clean.csv"
python3 "$SCRIPT_DIR/02_resolve_duplicates_and_exclude.py" "$DATA/interim/pilot_metrics_by_file.csv" \
    --cohort pilot --exclusions "$DATA/exclusions.csv" --condition-map "$DATA/pilot_condition_map.json" \
    --out "$DATA/processed/pilot_clean.csv"

combine() {  # combine <expansion.csv> <pilot.csv> <out.csv>
    python3 - "$1" "$2" "$3" <<'PYEOF'
import sys
import pandas as pd
exp, pilot, out = sys.argv[1:4]
pd.concat([pd.read_csv(exp), pd.read_csv(pilot)], ignore_index=True).to_csv(out, index=False)
PYEOF
}

P="$DATA/processed"
OUT="$REPO_ROOT/results/tables"

echo "=== 3. Combine cohorts and Winsorize ==="
combine "$P/expansion_clean.csv" "$P/pilot_clean.csv" "$P/combined_clean.csv"
python3 "$SCRIPT_DIR/03_winsorize.py" "$P/expansion_clean.csv" \
    --columns allogrooming,investigation --out "$P/expansion_winsorized.csv"
python3 "$SCRIPT_DIR/03_winsorize.py" "$P/combined_clean.csv" \
    --columns allogrooming,investigation --out "$P/combined_winsorized.csv"

echo "=== 4. Fit models (Results 3.1-3.2), with and without condition x day interaction ==="
for dataset in expansion_clean expansion_winsorized combined_clean combined_winsorized; do
    for outcome in allogrooming investigation; do
        python3 "$SCRIPT_DIR/04_fit_models.py" "$P/$dataset.csv" --outcome "$outcome" \
            > "$OUT/${dataset}_${outcome}.txt"
        python3 "$SCRIPT_DIR/04_fit_models.py" "$P/$dataset.csv" --outcome "$outcome" --interaction \
            > "$OUT/${dataset}_${outcome}_interaction.txt"
    done
done

echo "=== 5. Duration sensitivity: pilot truncated to 18.93 min (Results 3.2, Table 1) ==="
python3 "$SCRIPT_DIR/05_sensitivity_checks.py" truncate "$PILOT_RAW" --cutoff-frames 34078 --on-short-video keep \
    --out "$DATA/interim/pilot_t1893_metrics_by_file.csv"
python3 "$SCRIPT_DIR/02_resolve_duplicates_and_exclude.py" "$DATA/interim/pilot_t1893_metrics_by_file.csv" \
    --cohort pilot --exclusions "$DATA/exclusions.csv" --condition-map "$DATA/pilot_condition_map.json" \
    --out "$P/pilot_t1893_clean.csv"
combine "$P/expansion_clean.csv" "$P/pilot_t1893_clean.csv" "$P/combined_t1893.csv"
python3 "$SCRIPT_DIR/03_winsorize.py" "$P/combined_t1893.csv" \
    --columns allogrooming,investigation --out "$P/combined_t1893_winsorized.csv"
for dataset in combined_t1893 combined_t1893_winsorized; do
    for outcome in allogrooming investigation; do
        python3 "$SCRIPT_DIR/04_fit_models.py" "$P/$dataset.csv" --outcome "$outcome" > "$OUT/${dataset}_${outcome}.txt"
    done
done

echo "=== 6. Common 20-min window: nonparametric tests, trend test, absolute times, Figure (Results 3.3-3.4) ==="
for cohort in expansion pilot; do
    raw_var="$(echo "$cohort" | tr a-z A-Z)_RAW"
    python3 "$SCRIPT_DIR/05_sensitivity_checks.py" truncate "${!raw_var}" --cutoff-frames 36000 --on-short-video exclude \
        --out "$DATA/interim/${cohort}_t20_metrics_by_file.csv"
    python3 "$SCRIPT_DIR/02_resolve_duplicates_and_exclude.py" "$DATA/interim/${cohort}_t20_metrics_by_file.csv" \
        --cohort "$cohort" --exclusions "$DATA/exclusions.csv" --condition-map "$DATA/${cohort}_condition_map.json" \
        --out "$P/${cohort}_t20_clean.csv"
done
combine "$P/expansion_t20_clean.csv" "$P/pilot_t20_clean.csv" "$P/combined_t20.csv"
for outcome in allogrooming investigation; do
    python3 "$SCRIPT_DIR/05_sensitivity_checks.py" nonparametric "$P/combined_t20.csv" --outcome "$outcome" \
        > "$OUT/nonparametric_${outcome}.txt"
    python3 "$SCRIPT_DIR/05_sensitivity_checks.py" trend "$P/combined_t20.csv" --outcome "$outcome" \
        > "$OUT/trend_${outcome}.txt"
done
python3 "$SCRIPT_DIR/06_describe_effects.py" "$P/combined_t20.csv" --by-day > "$OUT/absolute_times.txt"
python3 "$SCRIPT_DIR/plot_cage_trajectories.py" "$P/combined_t20.csv" \
    --out "$REPO_ROOT/results/figures/fig1_cage_trajectories.png"

echo "=== Done. See $OUT/ ==="
