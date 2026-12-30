# XAU_SUPERBOT

A separate research/demo fork of the local XAU AI scalper project. It reuses the existing modular MT5 Expert Advisor and its offline research tools; it is not a new or independently proven trading strategy.

## What is included

- MQL5 Expert Advisor source and modular strategy, market-context, broker-adaptation, risk, execution, news, telemetry, and position-management components.
- Optional ONNX and online meta-filters. They are filters on EA-generated candidates, not an external LLM with authority to trade.
- Python dataset audit, purged walk-forward training, combinatorial validation, and ONNX export utilities.
- Inherited design notes retained in `UPSTREAM_NOTES.md` and `Docs/` for provenance. Their reported results apply to the upstream build/settings only and are not validation of this fork.

## Risk defaults

- `InpAllowRealMoney=false`.
- Telegram alerts are disabled by default; configure `InpTelegramEnabled`, `InpTelegramBotToken`, and `InpTelegramChatId` only in MT5 Expert Advisor Inputs.
- Telegram integration has alert authority only. It cannot place, modify, or close trades.
- Planned risk and hard cap default to 0.25% of equity per trade. Validation rejects a hard cap above 0.25%.
- Adaptive sizing can scale planned risk down to a 0.05% floor; it cannot exceed the 0.25% cap.
- Margin use defaults to at most 25% of free margin.
- Daily warning/emergency limits default to 1%/2%; maximum drawdown to 10%; weekly/monthly limits to 4%/8%.

These are guardrails, not a guarantee of maximum realized loss. Gaps, slippage, rejected/partial execution, broker rules, and minimum-lot constraints can change outcomes. The EA may refuse otherwise valid-looking entries when minimum volume exceeds its risk budget. Do not enable real-money trading based on a backtest or this README.

With `InpSymbolOverride` empty, the EA now trades the chart symbol; set it to a broker symbol to pin a different instrument. The strategy was originally developed for gold, so routing to another instrument does not mean its parameters or profitability have been validated there. Validate each intended symbol separately.

## Attach for demo forward testing

1. In MetaEditor, open `XAU_SUPERBOT.mq5` and compile with F7. The current source compiles with 0 errors and 0 warnings.
2. In MT5, open the broker symbol you intend to test on an M5 chart and refresh Navigator > Expert Advisors if needed.
3. Drag `XAU_SUPERBOT` onto the chart. Keep `InpEnabled=true` and `InpAllowRealMoney=false`. Leave `InpSymbolOverride` empty to use the chart symbol, or set it to another available symbol.
4. Allow Algo Trading in both the terminal toolbar and the EA's Common tab. Use a demo account for forward testing.
5. Check the Experts and Journal tabs for `[OnInit]`, `[ACP] SelfTest OK`, and `News=available`. If startup reports missing news data, permissions, symbol resolution, or a failed self-test, the EA will not enter trades; resolve that condition before continuing.

The EA can remain attached while idle because its session, market-health, risk, news, and execution gates reject entries. A successful attach or compile is not evidence of profitability. Keep real-money use disabled; G1-G8 validation remains incomplete or blocked for the current build and intended symbol.

## Build and test

1. Open `XAU_SUPERBOT.mq5` in MetaEditor and compile with F7.
2. In Strategy Tester, use the intended broker symbol, M5, real ticks, and verified commission/spread. Verify the applied input values and resolved symbol in the run log.
3. Run deterministic replay twice, then stress costs, test multiple disjoint forward periods, and validate on a second broker/demo feed. Record trade counts and uncertainty, not only profit factor.
4. Complete the gates in `Docs/GATES.md` from fresh runs. Existing pass notes in that file are inherited and do not count for this fork.
5. Keep real-money use disabled until all required validation is complete and independently reviewed.

### Telegram alerts

1. Create a Telegram bot through BotFather and obtain the bot token.
2. Obtain the target chat ID. Do not post either secret in source, journals, or Git.
3. In MT5, open Tools -> Options -> Expert Advisors and add `https://api.telegram.org` to the allowed WebRequest URLs.
4. Attach the EA with `InpTelegramEnabled=true`, enter the token and chat ID in Inputs, and keep `InpAllowRealMoney=false`.
5. Verify startup and closed-trade alerts on a demo account. The notifier never accepts Telegram commands.

Research script setup and commands are in `Research/README.md`. An ONNX model is optional and is intentionally not shipped; train it only from sufficient, audited, out-of-sample-labelled data. The model contract is documented in `Research/`.

## Research basis

See [`Docs/RESEARCH_NOTES.md`](Docs/RESEARCH_NOTES.md) for the MQL5.com research reviewed and the design decisions applied here.

## Export hygiene

The Git ignore rules exclude compiled binaries, locally generated models, test outputs, runtime logs, and per-account trade data. Review `git status` before any push. This project does not include credentials, terminal histories, account configuration, or runtime trade logs.

No profitability claim is made. Automated trading can lose all or more than the amount intended to risk, depending on market and execution conditions.
