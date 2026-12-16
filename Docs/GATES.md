# XAU_SUPERBOT Validation Gates

All gates below are **not run for this fork**. No upstream result applies because the risk profile and project snapshot have changed. Save each run's source revision, symbol/broker, date range, model mode, tester mode, and full inputs with its report.

| Gate | Check | Acceptance evidence | Status |
|---|---|---|---|
| G0 | Compile `XAU_SUPERBOT.mq5` in MetaEditor | 0 errors and 0 warnings | Not run |
| G1 | Repeat the same tester run and compare candidate logs | Identical decisions for identical data and inputs | Not run |
| G2 | Real-tick M5 gold smoke test with realistic spread, commission, and slippage | Initializes, logs decisions, respects risk and execution checks, no unexplained order errors | Not run |
| G3 | Stress spread, slippage, and commission above baseline | Degrades by rejecting weak/cost-sensitive setups; no claim based on a tiny sample | Not run |
| G4 | Purged walk-forward and CPCV/PBO on audited labelled data | Sufficient sample and positive lower confidence bound of net expectancy; no leakage | Not run |
| G5 | Monte Carlo trade-sequence resampling | 99th-percentile drawdown remains within the configured maximum | Not run |
| G6 | Parameter sensitivity around the selected configuration | Small perturbations do not cause catastrophic degradation | Not run |
| G7 | Repeat on an independent broker/feed | Symbol/account specification discovery works; behavior is measured, not assumed portable | Not run |
| G8 | Demo forward test, preferably 4-8 weeks | Forward behavior and execution divergence reviewed against tester results | Not run |
| G9 | Any real-money pilot | Explicit owner approval after independent review; risk stays within the 0.25% hard cap | Not run; disabled by default |

A backtest is not a forecast. Do not select a single best optimization pass; inspect neighboring parameter regions and forward periods. A passing software gate proves only the stated process criterion, not profitability.
