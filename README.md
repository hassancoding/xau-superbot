# XAU_SUPERBOT

A separate research/demo fork of the local XAU AI scalper project. It reuses the existing modular MT5 Expert Advisor and its offline research tools; it is not a new or independently proven trading strategy.

## What is included

- MQL5 Expert Advisor source and modular strategy, market-context, broker-adaptation, risk, execution, news, telemetry, and position-management components.
- Optional ONNX and online meta-filters. They are filters on EA-generated candidates, not an external LLM with authority to trade.
- Python dataset audit, purged walk-forward training, combinatorial validation, and ONNX export utilities.
- Inherited design notes retained in `UPSTREAM_NOTES.md` and `Docs/` for provenance. Their reported results apply to the upstream build/settings only and are not validation of this fork.

## Risk defaults

- `InpAllowRealMoney=false`.
- Planned risk and hard cap default to 0.25% of equity per trade. Validation rejects a hard cap above 0.25%.
- Margin use defaults to at most 25% of free margin.
- Daily warning/emergency limits default to 1%/2%; maximum drawdown to 10%; weekly/monthly limits to 4%/8%.

These are guardrails, not a guarantee of maximum realized loss. Gaps, slippage, rejected/partial execution, broker rules, and minimum-lot constraints can change outcomes. The EA may refuse otherwise valid-looking entries when minimum volume exceeds its risk budget. Do not enable real-money trading based on a backtest or this README.

## Build and test

1. Open `XAU_SUPERBOT.mq5` in MetaEditor and compile with F7.
2. In Strategy Tester, use the broker's gold symbol, M5, real ticks, and realistic commission/spread. Verify the applied input values in the run log.
3. Run deterministic replay twice, then stress costs, test multiple disjoint forward periods, and validate on a second broker/demo feed. Record trade counts and uncertainty, not only profit factor.
4. Complete the gates in `Docs/GATES.md` from fresh runs. Existing pass notes in that file are inherited and do not count for this fork.
5. Keep real-money use disabled until all required validation is complete and independently reviewed.

Research script setup and commands are in `Research/README.md`. An ONNX model is optional and is intentionally not shipped; train it only from sufficient, audited, out-of-sample-labelled data. The model contract is documented in `Research/`.

## Research basis

See [`Docs/RESEARCH_NOTES.md`](Docs/RESEARCH_NOTES.md) for the MQL5.com research reviewed and the design decisions applied here.

## Export hygiene

The Git ignore rules exclude compiled binaries, locally generated models, test outputs, runtime logs, and per-account trade data. Review `git status` before any push. This project does not include credentials, terminal histories, account configuration, or runtime trade logs.

No profitability claim is made. Automated trading can lose all or more than the amount intended to risk, depending on market and execution conditions.
