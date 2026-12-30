"""Build and audit the training set for the meta-model.

Usage
-----
    python build_dataset.py --obs XAUA_observations.csv --out dataset.csv

What it does
------------
1. Loads the labelled feature stream (24 frozen features + binary label).
2. Validates the feature contract (count, finiteness, ranges).
3. Reports the honest facts that decide whether training is meaningful at
   all: sample size, class balance, per-feature drift between the first and
   the second half of the sample (a PSI-style mean shift in sd units).
4. Writes a clean, time-ordered dataset plus a small JSON audit file.

This script never invents rows. If the sample is too small it says so and the
downstream trainers will refuse to produce a model.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd

from xaua_common import FEATURE_NAMES, N_FEATURES, default_files_dir, load_observations

MIN_USEFUL_ROWS = 200
MIN_USEFUL_WINS = 30
MIN_USEFUL_LOSSES = 30


def drift_report(df: pd.DataFrame) -> list[dict]:
    """Mean shift in pooled sd units, first half vs second half, per feature."""
    n = len(df)
    half = n // 2
    if half < 20:
        return []
    rows: list[dict] = []
    for i, name in enumerate(FEATURE_NAMES):
        a = df[f"x{i}"].to_numpy(dtype=float)[:half]
        b = df[f"x{i}"].to_numpy(dtype=float)[half:]
        pooled = np.sqrt(max(1e-12, 0.5 * (a.var(ddof=1) + b.var(ddof=1))))
        shift = float(abs(a.mean() - b.mean()) / pooled)
        rows.append({"feature": name, "shift_sd": round(shift, 3)})
    rows.sort(key=lambda r: r["shift_sd"], reverse=True)
    return rows


def main() -> int:
    ap = argparse.ArgumentParser(description="Build the XAUA meta-model dataset")
    ap.add_argument("--obs", default=None, help="path to XAUA_observations.csv")
    ap.add_argument("--out", default="dataset.csv", help="output dataset path")
    ap.add_argument("--audit", default="dataset_audit.json", help="output audit path")
    args = ap.parse_args()

    obs_path = Path(args.obs) if args.obs else default_files_dir() / "XAUA_observations.csv"
    if not obs_path.is_file():
        audit = {
            "source": str(obs_path),
            "rows": 0,
            "wins": 0,
            "losses": 0,
            "win_rate": 0.0,
            "features": N_FEATURES,
            "time_from": None,
            "time_to": None,
            "largest_drift": [],
            "verdict": "INSUFFICIENT: observation file not found",
        }
        out = Path(args.out)
        out.write_text("time," + ",".join([f"x{i}" for i in range(N_FEATURES)] + ["label"] + ["r_win", "r_loss"] ) + "\n", encoding="utf-8")
        Path(args.audit).write_text(json.dumps(audit, indent=2), encoding="utf-8")
        print("[build_dataset] INSUFFICIENT: observation file not found: " + str(obs_path))
        print(f"[build_dataset] wrote {out} and {args.audit}")
        return 2

    df = load_observations(obs_path)

    wins = int((df["label"] == 1).sum())
    losses = int(len(df) - wins)
    balance = wins / max(1, len(df))

    drifts = drift_report(df)

    audit = {
        "source": str(obs_path),
        "rows": int(len(df)),
        "wins": wins,
        "losses": losses,
        "win_rate": round(balance, 4),
        "features": N_FEATURES,
        "time_from": str(df["time"].min()) if "time" in df.columns else None,
        "time_to": str(df["time"].max()) if "time" in df.columns else None,
        "largest_drift": drifts[:5],
        "verdict": "",
    }

    problems = []
    if len(df) < MIN_USEFUL_ROWS:
        problems.append(f"only {len(df)} labelled rows (< {MIN_USEFUL_ROWS})")
    if wins < MIN_USEFUL_WINS:
        problems.append(f"only {wins} wins (< {MIN_USEFUL_WINS})")
    if losses < MIN_USEFUL_LOSSES:
        problems.append(f"only {losses} losses (< {MIN_USEFUL_LOSSES})")
    if drifts and drifts[0]["shift_sd"] > 1.0:
        problems.append(f"large feature drift on '{drifts[0]['feature']}' "
                        f"({drifts[0]['shift_sd']} sd)")

    if problems:
        audit["verdict"] = "INSUFFICIENT: " + "; ".join(problems)
        print("[build_dataset] " + audit["verdict"])
        print("[build_dataset] the dataset is still written for inspection, but")
        print("                train_meta.py will refuse to train on it.")
    else:
        audit["verdict"] = "OK"

    out = Path(args.out)
    df.to_csv(out, index=False)
    Path(args.audit).write_text(json.dumps(audit, indent=2), encoding="utf-8")

    print(f"[build_dataset] rows={audit['rows']} wins={wins} losses={losses} "
          f"win_rate={balance:.3f}")
    print(f"[build_dataset] wrote {out} and {args.audit}")
    print("[build_dataset] reminder: this sample contains only trades the EA "
          "actually took, so it is biased by its own filters. Shadow-candidate "
          "logs are needed to study rejected setups.")
    return 0 if audit["verdict"] == "OK" else 2


if __name__ == "__main__":
    raise SystemExit(main())
