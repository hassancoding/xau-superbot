"""Gate G1 - deterministic replay comparator.

Run the same EA on the same history twice (same inputs, same date range) and
this script proves the decisions were identical. Anything else means hidden
state, time-dependent branching or an uninitialised variable.

Usage
-----
    python replay_compare.py run_a/XAUA_candidates.csv run_b/XAUA_candidates.csv

Exit codes: 0 identical, 1 differs, 2 cannot compare.
"""

from __future__ import annotations

import sys
from pathlib import Path

import pandas as pd


def load(path: Path) -> pd.DataFrame:
    if not path.is_file():
        raise FileNotFoundError(path)
    sep = ";" if path.suffix.lower() != ".csv" else None
    if sep is None:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            first = fh.readline()
        sep = ";" if first.count(";") > first.count(",") else ","
    return pd.read_csv(path, sep=sep, dtype=str, keep_default_na=False)


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__)
        return 2
    a_path, b_path = Path(argv[1]), Path(argv[2])
    try:
        a = load(a_path)
        b = load(b_path)
    except FileNotFoundError as exc:
        print(f"[G1] missing file: {exc}")
        return 2

    if list(a.columns) != list(b.columns):
        print("[G1] column mismatch - different EA builds?")
        print(f"     A: {list(a.columns)}")
        print(f"     B: {list(b.columns)}")
        return 1

    n = min(len(a), len(b))
    if len(a) != len(b):
        print(f"[G1] row count differs: {len(a)} vs {len(b)} (first {n} compared)")

    diffs = 0
    for i in range(n):
        if not a.iloc[i].equals(b.iloc[i]):
            diffs += 1
            if diffs <= 5:
                print(f"[G1] first divergence at row {i}:")
                for col in a.columns:
                    if a.iloc[i][col] != b.iloc[i][col]:
                        print(f"     {col}: A={a.iloc[i][col]!r} B={b.iloc[i][col]!r}")

    if diffs == 0 and len(a) == len(b):
        print(f"[G1] PASS - {len(a)} identical candidate rows")
        return 0

    print(f"[G1] FAIL - {diffs} differing rows out of {n}")
    print("[G1] usual causes: spread/tick dependent branch, panel/object state, "
          "or a 'TimeCurrent()' decision without a bar-close guard.")
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
