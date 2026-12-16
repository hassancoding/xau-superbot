# Research stack (offline only)

This folder implements the research side of the blueprint (§8, §10 gates
G4–G7). **Nothing here trades.** The EA only ever consumes one artefact from
it: an ONNX file used as a *veto*.

## Why it is separate

The EA is a deterministic rule system plus an optional meta-filter. Training
must never happen inside the terminal: it needs purged cross-validation,
calibration and an overfitting check that would be dishonest to skip. Doing it
in Python keeps the MQL5 side auditable and keeps hyper-parameter search out
of the live loop.

## Pipeline

```
MT5 terminal                                Python (offline)
-----------                                 ----------------
XAUA_candidates.csv  ┐
XAUA_trades.csv      ├─► build_dataset.py ─► dataset.csv ─► train_meta.py ─┐
XAUA_observations.csv┘                       (audit)       (purged WFV)    │
                                                                           ├─► export_onnx.py ─► xau_meta.onnx
                                              cpcv.py ─► PBO estimate ─────┘        │
                                                                                    ▼
                                                              MQL5\Files\xau_meta.onnx
                                                              InpAiEnabled = true (veto only)
```

## Commands

```bat
pip install -r requirements.txt

python build_dataset.py --obs "%APPDATA%\MetaQuotes\Terminal\<id>\MQL5\Files\XAUA_observations.csv"
python train_meta.py    --dataset dataset.csv --kind logistic --folds 5 --embargo 20
python cpcv.py          --dataset dataset.csv --blocks 6 --embargo 20
python export_onnx.py   --dataset dataset.csv --kind gbt --verify
```

`XAUA_observations.csv` is written by `CXAModelMonitor` (one row per closed
trade that had a feature snapshot). If you have no such file yet, the EA is
still collecting — offline training is not yet meaningful.

## Hard rules baked into the scripts

- `build_dataset.py` refuses to bless fewer than 200 labelled rows, fewer than
  30 wins or 30 losses, and it reports per-feature drift between the first and
  second half of the sample.
- `train_meta.py` refuses to train below 200 rows and reports, per threshold,
  the **lower 95% bound** of expectancy in R. Only a positive lower bound on at
  least 30 accepted trades is worth acting on.
- `cpcv.py` reports a PBO-style proxy: if the best in-sample threshold keeps
  landing below the out-of-sample median, the selection is overfitting.
- `export_onnx.py` refuses below 200 rows and enforces the EA's graph contract
  (one `float32[1,24]` input, one `float32[1,1]` probability output).

## What these numbers cannot tell you

- The sample comes from trades the EA already accepted, so it is conditioned
  on the current filters. It cannot prove the base strategy has an edge; only
  the shadow logs plus the strategy-level expectancy can hint at that.
- Any result on fewer than a few hundred trades is a prior, not evidence.
- A model that passes PBO still decays: the EA watches Brier score and feature
  drift and will force itself back to shadow when they deteriorate.

## Files

| File | Purpose |
|---|---|
| `xaua_common.py` | feature contract, loaders, R economics |
| `build_dataset.py` | load, validate, audit, write `dataset.csv` |
| `train_meta.py` | purged walk-forward, thresholds, lower bound |
| `cpcv.py` | combinatorial purged CV + PBO proxy |
| `export_onnx.py` | train final model, export `[1,24] → [1,1]` ONNX |
| `requirements.txt` | dependencies |
