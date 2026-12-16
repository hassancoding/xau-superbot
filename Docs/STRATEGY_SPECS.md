# STRATEGY SPECS

Pre-registered before any result was seen. Each strategy documents hypothesis,
preconditions, trigger, invalidation, stop/target logic, regime, expected
frequency and the metric it must beat. Frequency figures are **estimates** to be
replaced by measured values from the candidate log.

Common rules: bar-close triggers on M5, one position, risk per trade from
`InpRiskPercentPerTrade`, stops normalised to the tick grid and never inside
`max(broker stops level, spread)`, targets taken from opposing liquidity, and
`cost_R <= InpMaxCostR` for every candidate.

---

## S1 — Liquidity Sweep Reversal (baseline, live by default)
- Hypothesis: stops beyond obvious levels are harvested; price reverts after
  displacement and a structure shift. Evidence status: Hypothesis (Osler for FX;
  gold untested).
- Preconditions: regime TREND (with bias) or RANGE extreme; sweep of a swing
  extreme / session extreme / PDH-PDL.
- Trigger: wick beyond the level with close back inside (depth 0.02–0.9 ATR),
  then MSS — a close beyond the first opposing minor swing formed after the
  sweep bar.
- Invalidation: no MSS; or the swept extreme is exceeded again before entry.
- Stop: swept extreme ± 0.30 ATR. Target: nearest opposing liquidity, then
  next two levels for extension.
- Failure modes: genuine breakouts mistaken for sweeps, thin liquidity, news.
- Expected frequency: low (a few per week per symbol) — selective by design.
- Must beat: net out-of-sample expectancy per trade > 0 after costs, with
  drawdown and consecutive-loss behaviour reported.

## S2 — Breakout + Retest
- Hypothesis: displacement through a level followed by a successful retest
  continues. Evidence: Hypothesis.
- Preconditions: regime BREAKOUT or TREND; BOS within the last 3 M5 bars;
  aligned displacement.
- Trigger: retest of the broken level. With `InpUseLimitAtRetest=true` a limit
  is placed at the level with expiry; otherwise price must be within 0.45 ATR.
- Invalidation: close back through the level (failed break); retest never comes
  (missed trade is acceptable — no chasing).
- Stop: level ∓ 0.55 ATR. Target: next liquidity.
- Failure modes: false breaks in ranges.

## S3 — Trend Pullback
- Hypothesis: a pullback into a discount zone inside an established trend
  resumes. Evidence: Hypothesis.
- Preconditions: regime TREND and matching structure bias; price retraced to
  the fast EMA by 0–1.6 ATR; price inside an FVG or order block.
- Trigger: aligned displacement resuming with the trend.
- Invalidation: opposing BOS; origin swing taken out.
- Stop: newest swing ± 0.35 ATR, or zone edge with buffer.
- Failure modes: trend exhaustion, late entries.

## S4 — Range Mean Reversion
- Hypothesis: extremes of a well-defined range revert. Evidence: Hypothesis.
- Preconditions: regime RANGE; range width <= 8 ATR; price in the outer 25%.
- Trigger: sweep + MSS at the extreme.
- Invalidation: range resolves into a breakout.
- Stop: range extreme ± 0.40 ATR. Target: opposite extreme or nearer liquidity.
- Failure modes: range turning into a breakout (this is why S2/S3 are blocked
  in RANGE and S4 is blocked in TREND/BREAKOUT).

## S5 — Session Opening Range
- Hypothesis: the initial London/NY range sets bias once liquidity is taken.
- Preconditions: session LONDON / OVERLAP / NY; opening-range window active.
- Trigger: M5 bar wicks beyond the opening-range high/low and closes back
  inside → trade toward the opposite side.
- Invalidation: no sweep; spread blow-out at the open (gated by spread/ATR).
- Stop: opposite side of the range ± 0.35 ATR; target: opposite range edge.

## S6 — Round-Number Reaction
- Hypothesis (Osler, FX): take-profit orders cluster at round numbers, stops
  just beyond. Evidence: FX-based → lower confidence on gold, scored lower.
- Preconditions: price within 0.5 ATR of a round level (10 USD grid at gold
  prices ≥ 1000) and an MSS away from it; regime not HIGH_VOL/DEAD.
- Trigger: wick through the round level and close back on the origin side.
- Stop: round level ± 0.30 ATR.

## S7 — Post-News Continuation (deferred, disabled)
- Hypothesis (Awartani et al.): gold keeps adjusting after FOMC shocks beyond
  the first minutes. Status: deferred to Phase 12+.
- Guard: only inside the explicit post-news window, never during the first
  spike; wide stop (1.5 ATR + 0.6 ATR); disabled by default.

---

## Router cells (§5.3, implemented in `ConditionRouter.mqh`)

| Condition | Primary | Secondary | Blocked |
|---|---|---|---|
| TREND_UP / TREND_DOWN | S3 | S1, S2, S6 | S4 |
| RANGE | S4 | S1, S6 | S2, S3 |
| BREAKOUT | S2 | S5 (open window) | S4, S1 |
| London/NY open window | S5 | S1 | S4 until the range is defined |
| HIGH_VOL / DEAD / NEWS / stale / wide spread | none | none | all entries |
| Post-news | S7 (disabled) | none | all else |

Only `InpLiveStrategy` can be `LIVE`; all other permitted cells are `SHADOW`
(logged, never traded) until they pass the §10 gates.
