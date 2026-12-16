"""Combinatorial purged cross-validation (CPCV) and probability of backtest
overfitting (PBO) for the XAUA meta-model.

Blueprint 8 asks for CPCV and a DSR/PBO style reality check instead of a single
walk-forward run. This script is deliberately small and explicit:

* It builds all C(k, 2) combinations of k contiguous blocks, purges an
  embargo gap around every test block, trains the model on the remaining
  blocks and scores the two held-out blocks.
* It records the out-of-sample expectancy per combination and then reports a
  selection-stability proxy: how often each probability threshold keeps a
  positive out-of-sample expectancy across combinations. This is *not* the
  full Bailey/Lopez de Prado PBO (that needs the full performance matrix);
  it is a cheap early warning that a threshold choice is unstable.

Usage
-----
    python cpcv.py --dataset dataset.csv --blocks 6 --embargo 20 --kind logistic

Read the output as a warning system, not as a certificate: a low PBO on 300
trades still proves nothing about the next 300.
"""

from __future__ import annotations

import argparse
import itertools
import json
from pathlib import Path

import numpy as np

from xaua_common import N_FEATURES, expected_r_matrix, load_dataset

MIN_ROWS = 200
THRESHOLDS = (0.45, 0.50, 0.55, 0.60, 0.65)


def make_estimator(kind: str):
    from sklearn.ensemble import GradientBoostingClassifier
    from sklearn.linear_model import LogisticRegression
    from sklearn.pipeline import Pipeline
    from sklearn.preprocessing import StandardScaler

    if kind == "logistic":
        return Pipeline([
            ("scale", StandardScaler()),
            ("clf", LogisticRegression(C=0.5, max_iter=1000, class_weight="balanced")),
        ])
    return GradientBoostingClassifier(
        n_estimators=150, learning_rate=0.05, max_depth=2,
        subsample=0.8, random_state=7,
    )


def split_blocks(n: int, blocks: int) -> list[np.ndarray]:
    edges = np.linspace(0, n, blocks + 1).astype(int)
    return [np.arange(edges[i], edges[i + 1]) for i in range(blocks)]


def expectancy_at(y: np.ndarray, p: np.ndarray, r: np.ndarray, thr: float) -> tuple[int, float]:
    sel = p >= thr
    n = int(sel.sum())
    if n == 0:
        return 0, float("nan")
    return n, float(r[sel].mean())


def main() -> int:
    ap = argparse.ArgumentParser(description="CPCV + PBO for the XAUA meta-model")
    ap.add_argument("--dataset", default="dataset.csv")
    ap.add_argument("--blocks", type=int, default=6)
    ap.add_argument("--embargo", type=int, default=20)
    ap.add_argument("--kind", choices=["logistic", "gbt"], default="logistic")
    ap.add_argument("--report", default="cpcv_report.json")
    args = ap.parse_args()

    df = load_dataset(args.dataset)
    n = len(df)
    if n < MIN_ROWS:
        print(f"[cpcv] REFUSED: {n} rows (< {MIN_ROWS})")
        return 2
    if args.blocks < 4 or args.blocks > 10:
        raise SystemExit("--blocks must be 4..10")

    X = df[[f"x{i}" for i in range(N_FEATURES)]].to_numpy(dtype=float)
    y = df["label"].to_numpy(dtype=int)
    r = expected_r_matrix(df)

    blocks = split_blocks(n, args.blocks)
    combos = list(itertools.combinations(range(args.blocks), 2))

    results = []
    for combo in combos:
        test_mask = np.zeros(n, dtype=bool)
        for b in combo:
            test_mask[blocks[b]] = True
        # purge an embargo window around every test block
        purge = np.zeros(n, dtype=bool)
        for b in combo:
            lo = max(0, blocks[b][0] - args.embargo)
            hi = min(n, blocks[b][-1] + 1 + args.embargo)
            purge[lo:hi] = True
        train_mask = ~purge
        if train_mask.sum() < 60 or len(np.unique(y[train_mask])) < 2:
            continue

        est = make_estimator(args.kind)
        est.fit(X[train_mask], y[train_mask])
        p = est.predict_proba(X[test_mask])[:, 1]
        yt = y[test_mask]
        rt = r[test_mask]

        row = {"tested_blocks": list(combo), "test_rows": int(test_mask.sum()), "thresholds": {}}
        for thr in THRESHOLDS:
            cnt, exp_r = expectancy_at(yt, p, rt, thr)
            row["thresholds"][str(thr)] = {"accepted": cnt, "expectancy_R": exp_r}
        results.append(row)

    if len(results) < 4:
        print("[cpcv] REFUSED: too few usable combinations; collect more data")
        return 2

    # PBO-style proxy: rank thresholds out-of-sample within each combination.
    thr_keys = [str(t) for t in THRESHOLDS]
    best_in_sample = []
    for row in results:
        best_thr = max(thr_keys, key=lambda k: row["thresholds"][k]["expectancy_R"]
                       if not np.isnan(row["thresholds"][k]["expectancy_R"]) else -9e9)
        best_in_sample.append((best_thr, row["thresholds"][best_thr]["expectancy_R"]))

    median_oos = {
        k: float(np.nanmedian([row["thresholds"][k]["expectancy_R"] for row in results]))
        for k in thr_keys
    }
    under = 0
    for thr, r_is in best_in_sample:
        if np.isnan(r_is):
            continue
        if r_is < median_oos[thr]:
            under += 1
    pbo = under / max(1, len(best_in_sample))

    summary = {
        "dataset": args.dataset,
        "rows": n,
        "blocks": args.blocks,
        "combinations_used": len(results),
        "embargo": args.embargo,
        "median_oos_expectancy_R": median_oos,
        "pbo": round(pbo, 3),
        "verdict": ("PBO high: selection is probably overfitting" if pbo > 0.5
                    else "PBO acceptable, still not proof"),
    }
    Path(args.report).write_text(json.dumps({"summary": summary, "combinations": results},
                                            indent=2), encoding="utf-8")

    print(json.dumps(summary, indent=2))
    print(f"[cpcv] wrote {args.report}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
