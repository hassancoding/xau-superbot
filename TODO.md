# TODO

## Complete
- [x] Inventory MQL5 expert sources and identify the three XAU projects.
- [x] Select the modular XAU AI scalper as the fork base; leave the original unchanged.
- [x] Copy source and research files into this isolated project; exclude compiled `.ex5` binaries.
- [x] Set conservative risk defaults and enforce a 0.25% per-trade hard cap.
- [x] Review current MQL5.com material on ONNX, AI integration, and robust optimization.
- [x] Add a disabled-by-default Telegram alert adapter; source and live-trading credentials remain separate.
- [x] Add and run four regression tests for the G1 replay comparator.
- [x] Make offline news calendar parsing line-oriented and reject empty/invalid event files; compile and verify strict-mode fail-closed behavior.

## Required before any live consideration
- [x] Compile `XAU_SUPERBOT.mq5` in MetaEditor; the native compiler generated the EA binary with 0 errors and 0 warnings.
- [ ] Rerun G1 deterministic replay after the chart-symbol resolver change (prior pinned XM GOLD pair had 399 identical candidate rows; repeat for current build and for each intended symbol).
- [ ] Complete G2 per intended symbol with intended tester defaults (US100Cash log confirms symbol resolution, but 25-trade result was PF 0.64 / -17.91 USD and used persisted looser risk limits. Confirm XM account type; set round-turn commission to $0/lot for Standard/Micro/Ultra Low or $7/lot for Zero, then rerun).
- [ ] Run G3 cost stress tests; reject fragile configurations (fresh 1.0x/1.5x/2.5x runs exist, but only 18 trades and results are inconclusive).
- [ ] Run G4 purged walk-forward and CPCV/PBO on a sufficiently large, audited labelled sample (full available 2026 sample: 30 observations, 9 wins, 21 losses; requires >=200 balanced rows; tick history begins 2026.01.02).
- [ ] Run G5 Monte Carlo drawdown/ruin analysis (full available 2026 sample: 38 trades; requires >=200).
- [ ] Run G6 parameter sensitivity (fresh baseline/72/78 runs each produced 18 trades and -51.77 USD; trade logs were byte-identical, so the variants did not demonstrate behavioral sensitivity; insufficient sample and no profitable baseline).
- [ ] Repeat portability on the current fork with an independent broker/feed; upstream portability evidence is not transferable.
- [ ] Complete 4-8 weeks of demo forward testing on the current fork.
- [x] Review generated files and publish only source/docs; account data and runtime logs are excluded.
- [x] Create the private `hassancoding/xau-superbot` GitHub repository and push the sanitized initial commit.
