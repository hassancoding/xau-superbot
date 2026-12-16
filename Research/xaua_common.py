"""Shared constants and loaders for the XAU_AI_SCALPER research stack.

The EA writes three artefacts into the terminal's MQL5\\Files folder:

    XAUA_candidates.csv    every candidate the router produced (taken/rejected)
    XAUA_trades.csv        every closed trade (ticket level)
    XAUA_observations.csv  the frozen 24-feature vector of every taken trade
                           plus its realised binary label (learned online by
                           ModelMonitor and used here for offline training)

Nothing in this folder places orders. It only reads those files and writes
models/metrics. All research output is evidence, never a promise.
"""

from __future__ import annotations

import os
from pathlib import Path

import numpy as np
import pandas as pd

# --- frozen feature contract (order MUST match Include/AI/FeatureEngine.mqh)
N_FEATURES = 24
FEATURE_NAMES = [
    "spread_atr",
    "cost_r",
    "atr1_atr5",
    "atr_ratio",
    "regime",
    "session",
    "dir",
    "score",
    "s_struct",
    "s_liq",
    "s_mom",
    "s_loc",
    "s_exec",
    "rr",
    "stop_atr",
    "level_atr",
    "round_atr",
    "premium_pos",
    "hour_sin",
    "hour_cos",
    "min_since_open",
    "spread_pct",
    "tick_age",
    "ai_prior",
]

IDX_COST_R = 1
IDX_RR = 13
# FeatureEngine normalises the reward/risk ratio by this divisor (f13 = rr/6).
RR_SCALE = 6.0

OBS_FILE = "XAUA_observations.csv"
CAND_FILE = "XAUA_candidates.csv"
TRADE_FILE = "XAUA_trades.csv"


def default_files_dir() -> Path:
    """Best-effort default: the MQL5\\Files folder next to this package."""
    env = os.environ.get("XAUA_FILES_DIR")
    if env:
        return Path(env)
    here = Path(__file__).resolve()
    for parent in here.parents:
        candidate = parent / "Files"
        if candidate.is_dir():
            return candidate
    return Path.cwd()


def load_observations(path: str | Path | None = None) -> pd.DataFrame:
    """Load the labelled feature stream written by CXAModelMonitor.

    Columns: time, label, f0..f23. Returns a time-sorted frame with the
    canonical ``x0..x23`` feature columns and a ``label`` column in {0,1}.
    """
    p = Path(path) if path is not None else default_files_dir() / OBS_FILE
    if not p.is_file():
        raise FileNotFoundError(f"observation file not found: {p}")

    df = pd.read_csv(p, sep=";")
    if "label" not in df.columns:
        raise ValueError(f"{p} has no 'label' column; wrong file?")

    feat_cols = [f"f{i}" for i in range(N_FEATURES)]
    missing = [c for c in feat_cols if c not in df.columns]
    if missing:
        raise ValueError(f"{p} is missing feature columns: {missing[:3]}...")

    out = pd.DataFrame()
    if "time" in df.columns:
        out["time"] = pd.to_datetime(df["time"], errors="coerce")
    for i, c in enumerate(feat_cols):
        out[f"x{i}"] = pd.to_numeric(df[c], errors="coerce")
    out["label"] = pd.to_numeric(df["label"], errors="coerce")

    out = out.dropna(subset=["label"])
    out = out[np.isfinite(out[[f"x{i}" for i in range(N_FEATURES)]].to_numpy()).all(axis=1)]
    out["label"] = out["label"].astype(int)
    if "time" in out.columns:
        out = out.sort_values("time").reset_index(drop=True)
    else:
        out = out.reset_index(drop=True)
    return out


def load_dataset(path: str | Path) -> pd.DataFrame:
    """Load either a raw observations file or an already-built dataset."""
    p = Path(path)
    with open(p, "r", encoding="utf-8", errors="replace") as fh:
        first = fh.readline()
    sep = ";" if first.count(";") > first.count(",") else ","
    head = pd.read_csv(p, sep=sep, nrows=0)
    if {"x0", "label"}.issubset(set(head.columns)):
        return pd.read_csv(p, sep=sep)
    return load_observations(p)


def expected_r_matrix(df: pd.DataFrame) -> np.ndarray:
    """Per-row R outcome using the EA's own economics.

    A win returns (rr - cost_R); a loss costs (1 + cost_R). This is exactly
    the Arbiter's ExpectedR formula, so offline numbers are comparable with
    what the EA optimises online.
    """
    rr = df[f"x{IDX_RR}"].to_numpy(dtype=float) * RR_SCALE
    cost = df[f"x{IDX_COST_R}"].to_numpy(dtype=float)
    win = df["label"].to_numpy(dtype=float)
    return win * (rr - cost) - (1.0 - win) * (1.0 + cost)
