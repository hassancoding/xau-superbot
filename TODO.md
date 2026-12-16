# TODO

## Complete
- [x] Inventory MQL5 expert sources and identify the three XAU projects.
- [x] Select the modular XAU AI scalper as the fork base; leave the original unchanged.
- [x] Copy source and research files into this isolated project; exclude compiled `.ex5` binaries.
- [x] Set conservative risk defaults and enforce a 0.25% per-trade hard cap.
- [x] Review current MQL5.com material on ONNX, AI integration, and robust optimization.

## Required before any live consideration
- [ ] Compile `XAU_SUPERBOT.mq5` in MetaEditor; resolve all warnings and errors.
- [ ] Run G1 deterministic replay on identical tester data and settings.
- [ ] Run G2 real-tick tester smoke test with realistic spread, commission, and slippage.
- [ ] Run G3 cost stress tests; reject fragile configurations.
- [ ] Run G4 purged walk-forward and CPCV/PBO on a sufficiently large, audited labelled sample.
- [ ] Run G5 Monte Carlo drawdown/ruin analysis and G6 parameter sensitivity.
- [ ] Repeat portability and forward demo gates on an independent broker/feed.
- [ ] Review all generated files and repository status; publish only source/docs, never account data or runtime logs.
- [ ] Create a private GitHub repository and push only after a repository name/account are confirmed and GitHub authentication is available.
