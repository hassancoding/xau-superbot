# TODO

## Complete
- [x] Inventory MQL5 expert sources and identify the three XAU projects.
- [x] Select the modular XAU AI scalper as the fork base; leave the original unchanged.
- [x] Copy source and research files into this isolated project; exclude compiled `.ex5` binaries.
- [x] Set conservative risk defaults and enforce a 0.25% per-trade hard cap.
- [x] Review current MQL5.com material on ONNX, AI integration, and robust optimization.

## Required before any live consideration
- [x] Compile `XAU_SUPERBOT.mq5` in MetaEditor; the native compiler generated the EA binary.
- [ ] Run G1 deterministic replay on identical tester data and settings.
- [ ] Run G2 real-tick tester smoke test with realistic spread, commission, and slippage.
- [ ] Run G3 cost stress tests; reject fragile configurations.
- [ ] Run G4 purged walk-forward and CPCV/PBO on a sufficiently large, audited labelled sample.
- [ ] Run G5 Monte Carlo drawdown/ruin analysis and G6 parameter sensitivity.
- [ ] Repeat portability and forward demo gates on an independent broker/feed.
- [x] Review generated files and publish only source/docs; account data and runtime logs are excluded.
- [x] Create the private `hassancoding/xau-superbot` GitHub repository and push the sanitized initial commit.
