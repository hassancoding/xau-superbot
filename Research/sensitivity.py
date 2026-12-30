"""Gate G6 - parameter sensitivity around a documented baseline."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import pandas as pd

MIN_TRADES = 30


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--baseline", required=True)
    ap.add_argument("--variants", nargs="*", default=[])
    ap.add_argument("--report", default="sensitivity_report.json")
    args = ap.parse_args()

    paths = [Path(args.baseline)] + [Path(p) for p in args.variants]
    existing = [p for p in paths if p.is_file()]
    if len(existing) < 3:
        report = {
            "verdict": "REFUSED",
            "reason": "requires baseline and at least two comparable tester reports",
            "reports_found": len(existing),
        }
    else:
        rows = []
        for path in existing:
            try:
                df = pd.read_csv(path, sep=";", dtype=str)
            except Exception:
                continue
            profit_cols = [c for c in df.columns if c.lower() in ("profit", "netprofit", "net_profit")]
            trade_cols = [c for c in df.columns if c.lower() in ("trades", "total_trades")]
            rows.append({
                "file": str(path),
                "trades": int(len(df)) if not trade_cols else int(pd.to_numeric(df[trade_cols[0]], errors="coerce").sum()),
                "net_profit": 0.0 if not profit_cols else float(pd.to_numeric(df[profit_cols[0]], errors="coerce").sum()),
            })
        if len(rows) < 3 or sum(r["trades"] for r in rows) < MIN_TRADES:
            report = {"verdict": "REFUSED", "reason": "not enough closed trades for sensitivity", "rows": rows}
        else:
            values = [r["net_profit"] for r in rows]
            worst = min(values)
            baseline = values[0]
            report = {
                "verdict": "PASS" if baseline > 0.0 and worst > baseline * 0.5 else "FAIL",
                "baseline_profit": round(baseline, 4),
                "worst_variant_profit": round(worst, 4),
                "rows": rows,
            }

    Path(args.report).write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))
    print(f"[G6] wrote {args.report}")
    return 0 if report["verdict"] == "PASS" else 2


if __name__ == "__main__":
    raise SystemExit(main())
