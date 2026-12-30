"""Gate G5 - trade-sequence Monte Carlo drawdown/ruin analysis."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd

MIN_TRADES = 200


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--trades", default="XAUA_trades.csv")
    ap.add_argument("--iterations", type=int, default=10000)
    ap.add_argument("--max-dd-pct", type=float, default=10.0)
    ap.add_argument("--report", default="monte_carlo_report.json")
    args = ap.parse_args()

    path = Path(args.trades)
    if not path.is_file():
        report = {"verdict": "REFUSED", "reason": "trade file not found", "trades": 0}
    else:
        df = pd.read_csv(path, sep=";", dtype=str)
        if len(df) < MIN_TRADES:
            report = {"verdict": "REFUSED", "reason": f"only {len(df)} trades (< {MIN_TRADES})", "trades": int(len(df))}
        else:
            profit = pd.to_numeric(df["profit"], errors="coerce").dropna().to_numpy(dtype=float)
            equity = pd.to_numeric(df["equity"], errors="coerce").dropna().to_numpy(dtype=float)
            if len(profit) < MIN_TRADES:
                report = {"verdict": "REFUSED", "reason": "fewer than 200 usable profit values", "trades": int(len(profit))}
            else:
                rng = np.random.default_rng(20261220)
                peak_dd = np.empty(args.iterations)
                ruin = np.zeros(args.iterations, dtype=bool)
                for i in range(args.iterations):
                    seq = rng.choice(profit, size=len(profit), replace=True)
                    start = float(equity[0]) if len(equity) else 10000.0
                    curve = start + np.cumsum(seq)
                    peaks = np.maximum.accumulate(curve)
                    dd = np.where(peaks > 0.0, (peaks - curve) / peaks * 100.0, 0.0)
                    peak_dd[i] = dd.max()
                    ruin[i] = peak_dd[i] >= args.max_dd_pct
                report = {
                    "verdict": "PASS" if np.percentile(peak_dd, 99) < args.max_dd_pct else "FAIL",
                    "trades": int(len(profit)),
                    "iterations": int(args.iterations),
                    "max_dd_pct_limit": float(args.max_dd_pct),
                    "p99_drawdown_pct": round(float(np.percentile(peak_dd, 99)), 4),
                    "ruin_fraction": round(float(ruin.mean()), 4),
                }

    Path(args.report).write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))
    print(f"[G5] wrote {args.report}")
    return 0 if report["verdict"] == "PASS" else 2


if __name__ == "__main__":
    raise SystemExit(main())
