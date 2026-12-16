# MQL5.com Research Notes

Reviewed 16 December 2026. Research informs engineering and validation choices; it does not establish an edge for XAU_SUPERBOT.

## Articles reviewed

- [AI Trading Platform: Why MetaTrader 5 Is the Best Choice for Algorithmic Trading with Python, ONNX, and AI Assistant](https://www.mql5.com/en/articles/22718), 22 June 2026. The article separates interactive external-LLM analysis from deterministic Strategy Tester logic. It recommends structured, validated signals, a dispatcher before execution, and an ONNX filter on a strategy-generated candidate rather than handing a model unrestricted order authority. It also emphasizes exact feature-order parity between training and MQL5 inference.
- [From "Best Pass" to Robust Solutions: Exploring the Optimization Surface in MetaTrader 5](https://www.mql5.com/en/articles/22578), 22 May 2026. The article recommends studying stable neighborhoods across parameter surfaces and independent forward periods rather than selecting a single best optimization pass. It highlights custom tester telemetry and warns that strong in-sample peaks can collapse out of sample.
- [How to use ONNX models in MQL5](https://www.mql5.com/en/articles/12373), 5 April 2023, and [An example of how to ensemble ONNX models in MQL5](https://www.mql5.com/en/articles/12433), 12 April 2023. These explain ONNX tensor shapes, matching training/inference preprocessing, and model ensembling. Their example models are explicitly demonstrative, not intended for live trading; their simple data splits and reported demonstrations are not accepted as validation evidence here.

## Applied decisions

- Keep order generation, risk checks, sizing, execution, and final approval deterministic and local to the EA. Do not add a network LLM to the live order path; WebRequest-driven analysis is not deterministic in the Strategy Tester.
- Retain the candidate-quality ONNX filter as optional and fail-closed when enabled without a valid model. Preserve the frozen feature contract and the existing Python export checks.
- Keep model training offline. Use the existing purged walk-forward, embargo, sample-size checks, and CPCV/PBO proxy rather than copying the articles' demonstration-only random splits.
- Prefer robust forward behavior and cost-adjusted expectancy over maximizing one backtest metric. Re-run every gate for this fork because changes to risk settings invalidate inherited measurements.
- Exclude generated ONNX weights and runtime account/trade records from the source export.

## Existing local methods

The upstream source already contains friction/spread checks, Garman-Klass volatility context, broker/account specification discovery, news blackouts, multi-timeframe and microstructure filters, strategy demotion, and detailed telemetry. The fork reuses these rather than layering duplicate indicators or unvalidated model ensembles on top. The linked implementation notes in the upstream project cite MQL5 articles 24236 and 24839 for friction and Garman-Klass; those pages could not be retrieved during this review, so no additional claims from them are relied upon.
