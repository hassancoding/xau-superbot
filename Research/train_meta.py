"""Purged, embargoed walk-forward evaluation of the meta-model.

Blueprint 8: a single train/test split is not evidence. This script uses
forward-chaining folds with an embargo gap (Lopez de Prado, purged CV) so that
no test row can leak into its own training set, and it reports the only metric
that matters for this EA: net expectancy per trade in R, after costs.

Usage
-----
    python train_meta.py --dataset dataset.csv --kind logistic --embargo 20
    python train_meta.py --dataset dataset.csv --kind gbt --folds 6

Output: a JSON + human table with, per fold and overall,
    AUC, Brier, log-loss, and accepted-trade expectancy in R at several
    probability thresholds (the EA's InpAiMinProbability lives here).

The script refuses to run on a sample that build_dataset.py called
insufficient: fitting a model to 40 trades is how people fool themselves.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd

from xaua_common import N_FEATURES, expected_r_matrix, load_dataset

MIN_ROWS = 200


def require_sklearn():
    try:
        from sklearn.ensemble import GradientBoostingClassifier
        from sklearn.linear_model import LogisticRegression
        from sklearn.pipeline import Pipeline
        from sklearn.preprocessing import StandardScaler
    except Exception as exc:  # pragma: no cover - environment dependent
        print(f"[train_meta] scikit-learn is required: {exc}", file=sys.stderr)
        raise SystemExit(3)
    return Pipeline, StandardScaler, LogisticRegression, GradientBoostingClassifier


def make_estimator(kind: str):
    Pipeline, StandardScaler, LogisticRegression, GradientBoostingClassifier = require_sklearn()
    if kind == "logistic":
        # Interpretable floor model. C kept small: the sample is tiny and a
        # strongly regularised linear model is the honest baseline.
        return Pipeline([
            ("scale", StandardScaler()),
            ("clf", LogisticRegression(C=0.5, max_iter=1000, class_weight="balanced")),
        ])
    if kind == "gbt":
        return GradientBoostingClassifier(
            n_estimators=150, learning_rate=0.05, max_depth=2,
            subsample=0.8, random_state=7,
        )
    raise SystemExit(f"unknown --kind {kind}")


def purged_forward_folds(n: int, folds: int, embargo: int):
    """Forward-chaining folds with an embargo gap before each test block."""
    block = n // (folds + 1)
    if block < 20:
        return
    for k in range(1, folds + 1):
        test_start = k * block
        test_end = n if k == folds else (k + 1) * block
        train_end = max(0, test_start - embargo)
        if train_end < 50:
            continue
        yield np.arange(0, train_end), np.arange(test_start, test_end)


def auc(y: np.ndarray, p: np.ndarray) -> float:
    """Rank-based AUC without extra dependencies."""
    pos = p[y == 1]
    neg = p[y == 0]
    if len(pos) == 0 or len(neg) == 0:
        return float("nan")
    order = np.argsort(np.concatenate([pos, neg]))
    ranks = np.empty(len(order), dtype=float)
    ranks[order] = np.arange(1, len(order) + 1)
    r_pos = ranks[: len(pos)].sum()
    return float((r_pos - len(pos) * (len(pos) + 1) / 2.0) / (len(pos) * len(neg)))


def evaluate(y: np.ndarray, p: np.ndarray, r_win: np.ndarray, r_loss: np.ndarray) -> dict:
    eps = 1e-12
    brier = float(np.mean((p - y) ** 2))
    logloss = float(-np.mean(y * np.log(p + eps) + (1 - y) * np.log(1 - p + eps)))
    out = {
        "rows": int(len(y)),
        "auc": round(auc(y, p), 4),
        "brier": round(brier, 4),
        "logloss": round(logloss, 4),
        "thresholds": [],
    }
    for thr in (0.40, 0.45, 0.50, 0.55, 0.60, 0.65, 0.70):
        sel = p >= thr
        n = int(sel.sum())
        if n == 0:
            continue
        r = np.where(y[sel] == 1, r_win[sel], -r_loss[sel])
        mean = float(r.mean())
        se = float(r.std(ddof=1) / np.sqrt(n)) if n > 1 else float("nan")
        out["thresholds"].append({
            "threshold": thr,
            "accepted": n,
            "accept_rate": round(n / len(y), 3),
            "win_rate": round(float(y[sel].mean()), 3),
            "expectancy_R": round(mean, 4),
            "expectancy_R_lo95": round(mean - 1.96 * se, 4) if n > 1 else None,
        })
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description="Purged walk-forward meta-model evaluation")
    ap.add_argument("--dataset", default="dataset.csv")
    ap.add_argument("--kind", choices=["logistic", "gbt"], default="logistic")
    ap.add_argument("--folds", type=int, default=5)
    ap.add_argument("--embargo", type=int, default=20,
                    help="rows skipped between train end and test start")
    ap.add_argument("--report", default="train_report.json")
    args = ap.parse_args()

    path = Path(args.dataset)
    df = load_dataset(path)

    if "label" not in df.columns:
        raise SystemExit("dataset has no label column")

    n = len(df)
    if n < MIN_ROWS:
        print(f"[train_meta] REFUSED: {n} rows (< {MIN_ROWS}). "
              f"A model trained on this would be curve fitting.", file=sys.stderr)
        return 2

    X = df[[f"x{i}" for i in range(N_FEATURES)]].to_numpy(dtype=float)
    y = df["label"].to_numpy(dtype=int)
    r = expected_r_matrix(df)

    folds = list(purged_forward_folds(n, args.folds, args.embargo))
    if not folds:
        print("[train_meta] REFUSED: not enough rows for the requested folds", file=sys.stderr)
        return 2

    fold_reports = []
    all_y: list[np.ndarray] = []
    all_p: list[np.ndarray] = []
    all_r: list[np.ndarray] = []

    for k, (tr, te) in enumerate(folds, start=1):
        if len(np.unique(y[tr])) < 2:
            print(f"[train_meta] fold {k}: training block has one class only, skipped")
            continue
        est = make_estimator(args.kind)
        est.fit(X[tr], y[tr])
        p = est.predict_proba(X[te])[:, 1]
        rep = evaluate(y[te], p, np.maximum(r[te], 0.0), np.maximum(-r[te], 0.0))
        rep["fold"] = k
        rep["train_rows"] = int(len(tr))
        rep["test_rows"] = int(len(te))
        fold_reports.append(rep)
        all_y.append(y[te]); all_p.append(p); all_r.append(r[te])
        print(f"[train_meta] fold {k}: train={len(tr)} test={len(te)} "
              f"auc={rep['auc']} brier={rep['brier']}")

    if not all_y:
        print("[train_meta] REFUSED: no usable folds", file=sys.stderr)
        return 2

    y_o = np.concatenate(all_y); p_o = np.concatenate(all_p); r_o = np.concatenate(all_r)
    overall = evaluate(y_o, p_o, np.maximum(r_o, 0.0), np.maximum(-r_o, 0.0))

    best = None
    for t in overall["thresholds"]:
        if t["accepted"] < 30 or t["expectancy_R_lo95"] is None:
            continue
        if best is None or t["expectancy_R_lo95"] > best["expectancy_R_lo95"]:
            best = t

    report = {
        "kind": args.kind,
        "dataset": str(path),
        "rows": n,
        "folds": fold_reports,
        "overall": overall,
        "recommended": best,
        "notes": [
            "Expectancy is computed with the EA's own economics: win = rr - cost_R, loss = 1 + cost_R.",
            "The lower 95% bound is the number to trust; if it is <= 0 there is no proven edge.",
            "The sample is conditioned on trades the EA already accepted, so it cannot "
            "tell you whether the base strategy is profitable.",
        ],
    }
    Path(args.report).write_text(json.dumps(report, indent=2), encoding="utf-8")

    print(f"[train_meta] overall auc={overall['auc']} brier={overall['brier']}")
    if best:
        print(f"[train_meta] recommended InpAiMinProbability >= {best['threshold']} "
              f"(accept {best['accept_rate'] * 100:.0f}%, exp {best['expectancy_R']:.3f}R, "
              f"lo95 {best['expectancy_R_lo95']:.3f}R)")
    else:
        print("[train_meta] no threshold has a positive lower bound on >= 30 trades: "
              "do not promote a model.")
    print(f"[train_meta] wrote {args.report}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
