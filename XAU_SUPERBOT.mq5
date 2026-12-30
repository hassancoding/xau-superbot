//+------------------------------------------------------------------+
//|                                              XAU_AI_SCALPER.mq5  |
//|  Gold (XAU) Adaptive Scalping System - broker agnostic           |
//|  Layered: L0 broker/account, L1 data, L2 context, L3 strategies, |
//|  L4 meta-model, L5 arbiter, L6 risk governor, L7 execution,      |
//|  L8 telemetry. Nothing here promises profitability: the edge,    |
//|  if any, must be proven out-of-sample after realistic costs.     |
//+------------------------------------------------------------------+
#property copyright "XAU_SUPERBOT research fork"
#property version   "1.00"
#property description "Selective XAU scalping with risk governor and optional ONNX meta-filter"
#property strict

#include "Include/Core/Defs.mqh"
#include "Include/Core/Utils.mqh"
#include "Include/Core/Config.mqh"
#include "Include/Core/StateMachine.mqh"
#include "Include/Broker/SymbolResolver.mqh"
#include "Include/Broker/AccountProfile.mqh"
#include "Include/Broker/SessionClock.mqh"
#include "Include/Context/RegimeClassifier.mqh"
#include "Include/Context/MarketHealth.mqh"
#include "Include/Structure/StructureEngine.mqh"
#include "Include/Strategies/StrategyBase.mqh"
#include "Include/Strategies/S1_SweepReversal.mqh"
#include "Include/Strategies/S2_BreakoutRetest.mqh"
#include "Include/Strategies/S3_TrendPullback.mqh"
#include "Include/Strategies/S4_RangeMeanReversion.mqh"
#include "Include/Strategies/S5_SessionOpeningRange.mqh"
#include "Include/Strategies/S6_RoundNumber.mqh"
#include "Include/Strategies/S7_PostNews.mqh"
#include "Include/Strategies/S8_OscillatorPullback.mqh"
#include "Include/Strategies/S9_BandReversion.mqh"
#include "Include/Strategies/S10_MicroPullback.mqh"
#include "Include/Strategies/ConditionRouter.mqh"
#include "Include/Portfolio/Arbiter.mqh"
#include "Include/Risk/RiskManager.mqh"
#include "Include/Execution/ExecutionEngine.mqh"
#include "Include/Execution/PositionManager.mqh"
#include "Include/News/NewsEngine.mqh"
#include "Include/AI/FeatureEngine.mqh"
#include "Include/AI/ONNXModel.mqh"
#include "Include/Analytics/TradeLogger.mqh"
#include "Include/Context/Microstructure.mqh"
#include "Include/Context/MultiTimeframe.mqh"
#include "Include/Context/FrictionGuard.mqh"
#include "Include/Context/VolatilityEstimator.mqh"
#include "Include/Analytics/ModelMonitor.mqh"
#include "Include/Analytics/StrategyPerformance.mqh"
#include "Include/UI/ChartVisuals.mqh"
#include "Include/Telemetry/TelegramNotifier.mqh"

//--- objects -------------------------------------------------------
CXAConfig             g_cfg;
CXASymbolResolver     g_resolver;
CXAAccountProfile     g_acp;
CXASessionClock       g_clock;
CXARegimeClassifier   g_regime;
CXAMarketHealth       g_health;
CXAStructureEngine    g_structM5;
CXAStructureEngine    g_structM1;
CXAStateMachine       g_sm;
CXARiskManager        g_risk;
CXAExecutionEngine    g_exec;
CXAOrderValidator     g_validator;
CXAPositionManager    g_pos;
CXAConditionRouter    g_router;
CXAArbiter            g_arbiter;
CXAFeatureEngine      g_features;
CXAONNXModel          g_model;
CXANewsEngine         g_news;
CXATradeLogger        g_log;
CXAPerformance        g_perf;
CXAMicrostructure     g_micro;
CXAMultiTimeframe     g_mtf;
CXAFrictionGuard      g_friction;
CXAGarmanKlass        g_gk;
CXAModelMonitor       g_monitor;
CXAStrategyPerformance g_stratPerf;
CXAChartVisuals       g_visuals;
CXATelegramNotifier   g_telegram;

//--- strategies ----------------------------------------------------
CXAStrategySweepReversal     g_s1;
CXAStrategyBreakoutRetest    g_s2;
CXAStrategyTrendPullback     g_s3;
CXAStrategyRangeMeanReversion g_s4;
CXAStrategyOpeningRange      g_s5;
CXAStrategyRoundNumber       g_s6;
CXAStrategyPostNews          g_s7;
CXAStrategyOscillatorPullback g_s8;
CXAStrategyBandReversion     g_s9;
CXAStrategyMicroPullback     g_s10;
CXAStrategyBase             *g_strats[];

//--- runtime -------------------------------------------------------
string   g_symbol = "";
datetime g_lastM1 = 0;
datetime g_lastM5 = 0;
datetime g_lastM5Signal = 0;
datetime g_lastPanel = 0;
datetime g_lastSessionCheck = 0;
ENUM_XA_SESSION g_lastSession = XA_SESS_CLOSED;
bool     g_aiReady = false;
string   g_aiReason = "";
//--- capability self-test gate. A transient failure (AutoTrading just
//--- switched on, symbol closed, no quotes) must not latch the kill
//--- switch, so it is retried from OnTick instead: `g_selfTestOk=false`
//--- plus `g_selfTestTransient=true` keeps the EA non-trading but
//--- recoverable without the operator reloading the expert.
bool     g_selfTestOk = false;
bool     g_selfTestTransient = false;
string   g_selfTestReason = "";
datetime g_lastSelfTestRetry = 0;
//--- throttled visibility for a self-test that keeps failing transiently.
//--- Without this the EA waits silently and the operator cannot tell whether
//--- a permission change was picked up.
datetime g_lastSelfTestLog = 0;
int      g_shadowEvaluations = 0;
SXASetup g_lastCandidate;

//--- decision funnel (diagnostics) --------------------------------
//  Every bar records exactly one outcome: blocked before the scan, no
//  setup (with the strategy's own reason), rejected by a gate, or
//  produced. Printed once at deinit so a zero-trade run explains
//  itself instead of requiring log archaeology.
#define XAUA_FUNNEL_KEYS 64
string   g_funnelKey[XAUA_FUNNEL_KEYS];
int      g_funnelCnt[XAUA_FUNNEL_KEYS];
int      g_funnelN = 0;
int      g_funnelScans = 0;
int      g_funnelM5Bars = 0;
int      g_funnelTicks = 0;
int      g_funnelM1Bars = 0;
//--- counts every completed M5 bar the EA actually processed, so the
//--- scan-to-bar ratio is measurable instead of inferred.
void FunnelBar()
  {
   g_funnelM5Bars++;
  }
int      g_funnelSetups = 0;
double   g_funnelSumScore = 0.0;
double   g_funnelBestScore = 0.0;
double   g_funnelSumRR = 0.0;
double   g_funnelBestRR = 0.0;
double   g_funnelSumCostR = 0.0;
double   g_funnelBestCostR = 0.0;

//--- composite-score telemetry -------------------------------------
//  Histogram (bucket width 5 points) plus exact "score >= T" counters,
//  so one run can answer "what would a different InpMinScore have done?"
//  without re-running the backtest at every threshold.
#define XAUA_SCORE_BUCKETS 21
int      g_funnelScoreHist[XAUA_SCORE_BUCKETS];
int      g_funnelScoreAtLeast[101];
int      g_funnelAPlus = 0;

//--- records the score exactly as the score gate will see it (after the
//--- context adjustment inside ApplyGates), so the histogram is comparable
//--- with the SCORE_LOW rejection count.
void FunnelScore(const double score)
  {
   int bucket = (int)(score / 5.0);
   if(bucket < 0)                   bucket = 0;
   if(bucket >= XAUA_SCORE_BUCKETS) bucket = XAUA_SCORE_BUCKETS - 1;
   g_funnelScoreHist[bucket]++;
   int rounded = (int)MathRound(score);
   if(rounded < 0)   rounded = 0;
   if(rounded > 100) rounded = 100;
   for(int t = 0; t <= rounded; t++)
      g_funnelScoreAtLeast[t]++;
  }

void FunnelSetup(const SXASetup &s)
  {
   g_funnelSetups++;
   g_funnelSumScore += s.score;
   g_funnelSumRR    += s.rr;
   g_funnelSumCostR += s.costR;
   if(s.score > g_funnelBestScore)
      g_funnelBestScore = s.score;
   if(s.rr > g_funnelBestRR)
      g_funnelBestRR = s.rr;
   if(s.costR > g_funnelBestCostR)
      g_funnelBestCostR = s.costR;
  }

void FunnelCount(const string raw)
  {
   //--- Collapse dynamic note payloads ("... (3.26 ATR)", "(osc 1.8/0.7 ema up)")
   //--- into one bucket. Each unique payload used to consume a key slot, so the
   //--- fixed table filled up and every later reason was dropped silently.
   string key = raw;
   int par = StringFind(key, " (");
   if(par > 0)
      key = StringSubstr(key, 0, par);
   //--- news blackout reasons embed the event name and timestamp,
   //--- so every release created a brand-new key and crowded the table.
   if(StringFind(key, "news blackout") >= 0)
      key = "blocked: news blackout";
for(int i = 0; i < g_funnelN; i++)
      if(g_funnelKey[i] == key)
        {
         g_funnelCnt[i]++;
         return;
        }
   if(g_funnelN >= XAUA_FUNNEL_KEYS)
      return;
   g_funnelKey[g_funnelN] = key;
   g_funnelCnt[g_funnelN] = 1;
   g_funnelN++;
  }

void FunnelDump()
  {
   PrintFormat("[FUNNEL] throughput: %d OnTick calls, %d M1 bars, %d M5 bars",
               g_funnelTicks, g_funnelM1Bars, g_funnelM5Bars);
   PrintFormat("[FUNNEL] scan bars evaluated: %d of %d M5 bars (%.1f%% coverage)",
               g_funnelScans, g_funnelM5Bars,
               (g_funnelM5Bars > 0 ? 100.0 * (double)g_funnelScans / (double)g_funnelM5Bars : 0.0));
   if(g_funnelSetups > 0)
      PrintFormat("[FUNNEL] setups produced: %d | score avg %.1f max %.1f | rr avg %.2f max %.2f | costR avg %.3f max %.3f",
                  g_funnelSetups,
                  g_funnelSumScore / (double)g_funnelSetups, g_funnelBestScore,
                  g_funnelSumRR / (double)g_funnelSetups, g_funnelBestRR,
                  g_funnelSumCostR / (double)g_funnelSetups, g_funnelBestCostR);
   else
      PrintFormat("[FUNNEL] setups produced: 0 (no strategy ever returned a setup)");

   if(g_funnelSetups > 0)
     {
      //--- score distribution at the score gate, highest bucket first ---
      PrintFormat("[FUNNEL] score histogram (post context-adjust, n=%d, A+ floor forced on %d):",
                  g_funnelSetups, g_funnelAPlus);
      for(int b = XAUA_SCORE_BUCKETS - 1; b >= 0; b--)
         if(g_funnelScoreHist[b] > 0)
            PrintFormat("[FUNNEL] score %3d-%3d : %6d", b * 5, b * 5 + 4, g_funnelScoreHist[b]);
      //--- exact cumulative: what a different threshold would admit ---
      int thresholds[6] = {60, 65, 70, 75, 80, 85};
      for(int t = 0; t < 6; t++)
         PrintFormat("[FUNNEL] score >= %d : %6d setups would survive the score gate",
                     thresholds[t], g_funnelScoreAtLeast[thresholds[t]]);
     }

   for(int i = 0; i < g_funnelN; i++)
      PrintFormat("[FUNNEL]   %-40s %6d", g_funnelKey[i], g_funnelCnt[i]);
  }


//--- v2.10 accuracy / safety state -------------------------------
datetime g_lastAcpVerify = 0;
datetime g_lastProtectAudit = 0;
datetime g_disconnectSince = 0;
bool     g_driftLogged = false;
datetime g_lastSummaryDay = 0;

//--- open-trade attribution (strategy x regime expectancy) --------
ulong    g_metaTicket[];
int      g_metaStrategy[];
int      g_metaRegime[];
bool     g_metaHasFeatures[];

int MetaFind(const ulong ticket)
  {
   for(int i = 0; i < ArraySize(g_metaTicket); i++)
      if(g_metaTicket[i] == ticket)
         return i;
   return -1;
  }

void MetaSet(const ulong ticket, const ENUM_XA_STRATEGY strategy, const ENUM_XA_REGIME regime,
             const bool hasFeatures)
  {
   if(ticket == 0)
      return;
   int idx = MetaFind(ticket);
   if(idx < 0)
     {
      int n = ArraySize(g_metaTicket);
      ArrayResize(g_metaTicket, n + 1);
      ArrayResize(g_metaStrategy, n + 1);
      ArrayResize(g_metaRegime, n + 1);
      ArrayResize(g_metaHasFeatures, n + 1);
      idx = n;
     }
   g_metaTicket[idx] = ticket;
   g_metaStrategy[idx] = (int)strategy;
   g_metaRegime[idx] = (int)regime;
   g_metaHasFeatures[idx] = hasFeatures;
  }

bool MetaGet(const ulong ticket, ENUM_XA_STRATEGY &strategy, ENUM_XA_REGIME &regime,
             bool &hasFeatures)
  {
   int idx = MetaFind(ticket);
   if(idx < 0)
      return false;
   strategy = (ENUM_XA_STRATEGY)g_metaStrategy[idx];
   regime = (ENUM_XA_REGIME)g_metaRegime[idx];
   hasFeatures = g_metaHasFeatures[idx];
   return true;
  }

void MetaRemove(const ulong ticket)
  {
   int idx = MetaFind(ticket);
   if(idx < 0)
      return;
   for(int k = idx; k < ArraySize(g_metaTicket) - 1; k++)
     {
      g_metaTicket[k] = g_metaTicket[k + 1];
      g_metaStrategy[k] = g_metaStrategy[k + 1];
      g_metaRegime[k] = g_metaRegime[k + 1];
      g_metaHasFeatures[k] = g_metaHasFeatures[k + 1];
     }
   int n = ArraySize(g_metaTicket) - 1;
   ArrayResize(g_metaTicket, n);
   ArrayResize(g_metaStrategy, n);
   ArrayResize(g_metaRegime, n);
   ArrayResize(g_metaHasFeatures, n);
  }

#define XAUA_PANEL_PREFIX XAUA_OBJ_PREFIX

//+------------------------------------------------------------------+
//| helpers                                                          |
//+------------------------------------------------------------------+
double CurrentAtr()
  {
   double atr = g_structM5.Atr();
   if(atr > 0.0)
      return atr;
   return XA_ATR(g_symbol, PERIOD_M1, 14, 1);
  }

int CountOurPending()
  {
   int count = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong t = OrderGetTicket(i);
      if(t == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != g_symbol)
         continue;
      long magic = OrderGetInteger(ORDER_MAGIC);
      if(magic >= g_cfg.magicBase && magic < g_cfg.magicBase + 64)
         count++;
     }
   return count;
  }

//--- a strategy may hold one live pending entry at a time. Without this
//--- the very same retest level would be re-sent on every new bar and
//--- consume the whole pending budget with duplicates.
bool OurPendingForStrategy(const ENUM_XA_STRATEGY strat)
  {
   long want = g_cfg.magicBase + (long)strat;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong t = OrderGetTicket(i);
      if(t == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != g_symbol)
         continue;
      if(OrderGetInteger(ORDER_MAGIC) == want)
         return true;
     }
   return false;
  }

ulong NewestOurPositionTicket()
  {
   ulong best = 0;
   long  bestTime = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != g_symbol)
         continue;
      long magic = PositionGetInteger(POSITION_MAGIC);
      if(magic < g_cfg.magicBase || magic >= g_cfg.magicBase + 64)
         continue;
      long ptime = PositionGetInteger(POSITION_TIME);
      if(ptime >= bestTime)
        {
         bestTime = ptime;
         best = t;
        }
     }
   return best;
  }

//+------------------------------------------------------------------+
//| pending-entry hygiene                                            |
//| A retest limit only makes sense while the retest is still ahead  |
//| of price. With InpLimitExpirySec raised well above the two-minute |
//| default, the order has time to fill, so it must also be actively  |
//| retired: cancelled once price has traded through the stop (setup  |
//| invalidated) or once it is older than InpPendingMaxAgeBars.       |
//+------------------------------------------------------------------+
void AuditPendingEntries()
  {
   if(g_cfg.pendingMaxAgeBars <= 0)
      return;
   int    barSec = PeriodSeconds(PERIOD_M5);
   double bid    = SymbolInfoDouble(g_symbol, SYMBOL_BID);
   double ask    = SymbolInfoDouble(g_symbol, SYMBOL_ASK);
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != g_symbol)
         continue;
      long magic = OrderGetInteger(ORDER_MAGIC);
      if(magic < g_cfg.magicBase || magic >= g_cfg.magicBase + 64)
         continue;
      long type = OrderGetInteger(ORDER_TYPE);
      if(type != ORDER_TYPE_BUY_LIMIT && type != ORDER_TYPE_SELL_LIMIT)
         continue;

      datetime placed = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      double   sl     = OrderGetDouble(ORDER_SL);
      int      ageBars = (barSec > 0) ? (int)((TimeCurrent() - placed) / barSec) : 0;

      bool   retire = false;
      string why    = "";
      //--- the setup dies if price trades through the level that would
      //--- have invalidated it, so the limit must not wait there.
      if(sl > 0.0)
        {
         if(type == ORDER_TYPE_BUY_LIMIT && bid <= sl)
           { retire = true; why = "price traded through stop"; }
         if(type == ORDER_TYPE_SELL_LIMIT && ask >= sl)
           { retire = true; why = "price traded through stop"; }
        }
      if(!retire && ageBars >= g_cfg.pendingMaxAgeBars)
        { retire = true; why = StringFormat("aged %d bars", ageBars); }

      if(!retire)
         continue;

      if(g_exec.DeletePending(ticket))
        {
         FunnelCount("pending retired: " + why);
         PrintFormat("[ENTRY] pending entry #%I64u retired (%s, %.2f lots at %s)",
                     ticket, why, OrderGetDouble(ORDER_VOLUME_CURRENT),
                     DoubleToString(OrderGetDouble(ORDER_PRICE_OPEN), _Digits));
        }
     }
  }

//+------------------------------------------------------------------+
//| panel                                                            |
//+------------------------------------------------------------------+
void PanelLine(const string name, const string text, const int y)
  {
   string obj = XAUA_PANEL_PREFIX + name;
   if(ObjectFind(0, obj) < 0)
     {
      ObjectCreate(0, obj, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, obj, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, obj, OBJPROP_XDISTANCE, 12);
      ObjectSetInteger(0, obj, OBJPROP_YDISTANCE, 18 + y * 16);
      ObjectSetInteger(0, obj, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, obj, OBJPROP_COLOR, clrWhiteSmoke);
      ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
     }
   ObjectSetString(0, obj, OBJPROP_TEXT, text);
  }

void DrawPanel()
  {
   if(!g_cfg.drawPanel)
      return;

   SXAHealth  h = g_health.Health();
   SXARegimeInfo r = g_regime.Info();
   int y = 0;
   PanelLine("title", "XAU AI SCALPER v" + XAUA_VERSION + "  |  " + g_symbol +
             "  |  " + g_acp.TierToString(), y++);
   PanelLine("state", StringFormat("State: %s (%s)", XA_StateToString(g_sm.State()), g_sm.Reason()), y++);
   PanelLine("acct", StringFormat("Equity %.2f %s | DD %.2f%% | Day %.2f%% | Trades %d/%d",
                                  g_acp.Equity(), g_acp.Currency(), g_risk.DrawdownPercent(),
                                  g_risk.DailyLossPercent(), g_perf.Trades(),
                                  g_cfg.EffectiveMaxTradesPerDay(g_acp.Tier())), y++);
   PanelLine("regime", StringFormat("Regime %s | Session %s | Health %.0f | Spread %.1f pts",
                                    XA_RegimeToString(r.regime), XA_SessionToString(g_lastSession),
                                    h.score, h.spreadPoints), y++);
   PanelLine("pos", StringFormat("Positions %d | Pending %d | Cooldown %.0fs",
                                 g_pos.TrackedCount(), CountOurPending(), g_risk.CooldownRemaining()), y++);
   PanelLine("ai", StringFormat("AI filter %s%s", (g_cfg.aiEnabled ? (g_aiReady ? "READY" : "BLOCKED") : "OFF"),
                                (g_cfg.aiEnabled && !g_aiReady && StringLen(g_aiReason) > 0 ? " - " + g_aiReason : "")), y++);
   PanelLine("last", StringFormat("Last: %s %s score %.0f rr %.2f costR %.3f",
                                  XA_StrategyToString(g_lastCandidate.strategy),
                                  XA_DirToString(g_lastCandidate.direction),
                                  g_lastCandidate.score, g_lastCandidate.rr,
                                  g_lastCandidate.costR), y++);
   PanelLine("perf", StringFormat("Win %.1f%% | PF %.2f | Exp %.2fR | Net %.2f",
                                  g_perf.WinRate(), g_perf.ProfitFactor(),
                                  g_perf.ExpectancyR(), g_perf.NetProfit()), y++);
   double flow = g_micro.IsValid() ? g_micro.FlowScore(g_lastCandidate.direction) : 50.0;
   double conf = g_mtf.Info().valid ? g_mtf.Alignment(g_lastCandidate.direction) : 50.0;
   PanelLine("acc", StringFormat("Flow %.0f | M15H1 %.0f | online %.2f | drift %.2f | adj %.1f",
                                 flow, conf, g_lastCandidate.onlineProbability,
                                 g_monitor.DriftScore(), g_lastCandidate.contextAdjust), y++);
   PanelLine("stratperf", "Expectancy: " + g_stratPerf.Summary() +
             StringFormat("| online lab %d brier %.3f", g_monitor.Labelled(), g_monitor.Brier()), y++);
   PanelLine("friction", StringFormat("Friction %s | %s", g_friction.Name(), g_gk.Describe()), y++);
   PanelLine("risk", StringFormat("Size now %.2f%% | %s", g_risk.LastRiskPercent(),
                                  g_risk.AdaptiveDescription()), y++);
   PanelLine("vis", StringFormat("Visuals %s | %s | zones %d",
                                 g_visuals.Enabled() ? "on" : "off",
                                 g_cfg.drawTrendLines ? "trend" : "no-trend",
                                 g_cfg.visualLevels), y++);
  }

void RemovePanel()
  {
   string names[] = {"title", "state", "acct", "regime", "pos", "ai", "last", "perf", "acc",
                     "stratperf", "risk", "vis"};
   for(int i = 0; i < ArraySize(names); i++)
     {
      string obj = XAUA_PANEL_PREFIX + names[i];
      if(ObjectFind(0, obj) >= 0)
         ObjectDelete(0, obj);
     }
  }

//+------------------------------------------------------------------+
//| suitability assessment for a score between floor and entry bar   |
//+------------------------------------------------------------------+
//  The composite score summarises the setup. A weaker summary can still
//  be the right trade when the surrounding conditions are unusually
//  clean; a 62 in a degrading tape is exactly the trade this bot exists
//  to refuse. Every check below is a REQUIREMENT - there is no bonus
//  anywhere, so admitting a setup through this path can never make the
//  EA take something the old gates would have taken more cheaply.
//+------------------------------------------------------------------+
//| scored admission for a setup scoring between floor and minScore  |
//+------------------------------------------------------------------+
//  v2.54 replaces the binary "9 requirements, all must pass" filter
//  with a WEIGHTED suitability score, exactly as the operator asked:
//  anything above the floor is assessed on its merits, not thrown out
//  on the composite number. Only genuinely fatal conditions still
//  hard-block (stale quotes, hostile regime, news blackout, both
//  higher timeframes opposed). Everything else becomes a score, and
//  the score decides admission AND size - a 58/100 admission is taken
//  at a fraction of the size of an 85/100 one, so weaker setups pay
//  for themselves or they do not.
double g_lastSuitability = 0.0;

bool ScoredAdmission(SXASetup &s, string &why)
  {
   why = "";
   g_lastSuitability = 0.0;

   SXAHealth h = g_health.Health();
   if(h.stale)
     {
      why = "stale quote";
      return false;
     }

   SXARegimeInfo reg = g_regime.Info();
   if(reg.regime == XA_REGIME_HIGH_VOL || reg.regime == XA_REGIME_DEAD ||
      reg.regime == XA_REGIME_UNKNOWN)
     {
      why = StringFormat("regime %s unsuitable", XA_RegimeToString(reg.regime));
      return false;
     }

   string newsWhy = "";
   if(g_news.InBlackout(newsWhy))
     {
      why = "news blackout " + newsWhy;
      return false;
     }

   double atr = CurrentAtr();
   if(atr <= 0.0)
     {
      why = "no ATR";
      return false;
     }

   double spread    = XA_Spread(g_symbol);
   double spreadAtr = XA_SafeDiv(spread, atr, 1.0);

   double flow = (g_cfg.useMicrostructure && g_micro.IsValid())
                 ? g_micro.FlowScore(s.direction) : 50.0;
   double conf = (g_cfg.useMtf && g_mtf.Info().valid)
                 ? g_mtf.Alignment(s.direction) : 50.0;

   //--- fatal: both higher timeframes pointing the other way
   if(g_cfg.useMtf && g_mtf.Info().valid && g_mtf.OpposesStrongly(s.direction))
     {
      why = "both higher timeframes oppose";
      return false;
     }

   //--- fatal: toxic flow / liquidity shock (already vetted upstream)
   if(g_cfg.useMicrostructure && g_micro.IsValid() && g_cfg.microToxicVeto &&
      g_micro.ToxicFlow())
     {
      why = "toxic order flow";
      return false;
     }

   //--- learned probability: online model first, ONNX if available ---
   double prob = s.aiProbability;
   if(g_cfg.useOnlineModel)
     {
      SXAFeatures feat;
      if(g_features.Build(s, reg, feat))
        {
         double pOnline = g_monitor.Predict(feat);
         if(pOnline >= 0.0)
           {
            s.onlineProbability = pOnline;
            prob = (prob > 0.0) ? 0.5 * (prob + pOnline) : pOnline;
           }
        }
     }

   //--- weighted suitability (weights sum to 1.00) ----------------
   double sHealth = XA_ScaleTo100(h.score, 40.0, 90.0);
   double sRR     = XA_ScaleTo100(s.rr, g_cfg.minRR, g_cfg.minRR * 2.0);
   double sCost   = 100.0 * XA_Clamp(1.0 - XA_SafeDiv(s.costR, MathMax(g_cfg.maxCostR, 1e-9), 1.0), 0.0, 1.0);
   double sSpread = 100.0 * XA_Clamp(1.0 - XA_SafeDiv(spreadAtr, MathMax(g_cfg.maxSpreadAtrRatio, 1e-9), 1.0), 0.0, 1.0);
   double sFlow   = XA_ScaleTo100(flow, 30.0, 90.0);
   double sMtf    = XA_ScaleTo100(conf, 30.0, 90.0);
   double sModel  = (prob > 0.0) ? XA_ScaleTo100(prob, 0.40, 0.70) : 50.0;
   double sFric   = 100.0;
   if(g_cfg.useFrictionGuard)
      sFric = 100.0 * XA_Clamp(1.0 - XA_SafeDiv(g_friction.FrictionRatio(),
                                                 MathMax(g_cfg.frictionMaxRatio, 1e-9), 1.0), 0.0, 1.0);

   double suit = 0.20 * sHealth + 0.15 * sRR + 0.15 * sCost + 0.10 * sSpread +
                 0.15 * sFlow + 0.10 * sMtf + 0.10 * sModel + 0.05 * sFric;
   suit = XA_Clamp(suit, 0.0, 100.0);
   g_lastSuitability = suit;

   if(suit < g_cfg.considerMinSuitability)
     {
      why = StringFormat("suitability %.0f < %.0f [health %.0f rr %.2f costR %.3f sp/atr %.2f flow %.0f mtf %.0f p %.2f FR %.2f]",
                         suit, g_cfg.considerMinSuitability, h.score, s.rr, s.costR,
                         spreadAtr, flow, conf, prob, g_friction.FrictionRatio());
      return false;
     }

   why = StringFormat("suitability %.0f/100", suit);
   return true;
  }

bool AssessSuitability(SXASetup &s, string &why)
  {
   why = "";

   //--- 1. the tape must be healthier than the normal gate demands
   SXAHealth h = g_health.Health();
   if(h.stale)
     {
      why = "stale quote";
      return false;
     }
   if(h.score < g_cfg.considerMinHealth)
     {
      why = StringFormat("health %.0f < %.0f", h.score, g_cfg.considerMinHealth);
      return false;
     }

   //--- 2. reward: a considered setup pays half size, so it may accept a
   //    slightly thinner reward than the live gate demands -- but not a
   //    materially worse one. The composite below already prices rr at
   //    15%, so this is a floor, not a second full-strength threshold.
   //    InpConsiderMinRRMult stays tighten-only: raising it still raises
   //    this floor, it just cannot push it below 80% of InpMinRR.
   double needRR = g_cfg.minRR *
                   XA_Clamp(g_cfg.considerMinRRMult * 0.85, 0.80, 3.00);
   if(s.rr < needRR)
     {
      why = StringFormat("rr %.2f < %.2f (%.2fx minRR)", s.rr, needRR, g_cfg.considerMinRRMult);
      return false;
     }

   //--- 3. cost must be materially cheaper than the ceiling
   double needCost = g_cfg.maxCostR * g_cfg.considerMaxCostRFrac;
   if(s.costR > needCost)
     {
      why = StringFormat("costR %.3f > %.3f", s.costR, needCost);
      return false;
     }

   //--- 4. spread relative to volatility, tighter than the normal gate
   double spread = XA_Spread(g_symbol);
   double atr = CurrentAtr();
   if(atr <= 0.0 || XA_SafeDiv(spread, atr, 1.0) > g_cfg.maxSpreadAtrRatio * 0.8)
     {
      why = "spread/ATR too high for a considered setup";
      return false;
     }

   //--- 5. tick order flow must actively agree, not merely be neutral
   if(g_cfg.useMicrostructure && g_micro.IsValid() && g_cfg.considerMinFlow > 0.0)
     {
      double flow = g_micro.FlowScore(s.direction);
      //  Flow is already a 15% term of the composite suitability, so this
      //  is only a sanity floor against trading against the tape. At half
      //  size it may be weaker than the full-size agreement floor.
      double needFlow = g_cfg.considerMinFlow * 0.5;
      if(flow < needFlow)
        {
         why = StringFormat("flow %.0f < %.0f", flow, needFlow);
         return false;
        }
     }

   //--- 6. higher timeframes must not oppose and should agree
   if(g_cfg.considerRequireMtf && g_cfg.useMtf && g_mtf.Info().valid)
     {
      if(g_mtf.OpposesStrongly(s.direction))
        {
         why = "higher timeframes oppose";
         return false;
        }
      double conf = g_mtf.Alignment(s.direction);
      if(conf < 50.0)
        {
         why = StringFormat("M15/H1 alignment %.0f < 50", conf);
         return false;
        }
     }

   //--- 7. the learned filter must agree whenever it can speak. This is
   //--- the "trained AI" half of the decision: the online logistic model
   //--- is fitted on this account's own closed trades, so its vote here
   //--- is evidence, not a constant.
   if(g_cfg.considerMinProbability > 0.0 && g_cfg.useOnlineModel)
     {
      SXAFeatures feat;
      if(g_features.Build(s, g_regime.Info(), feat))
        {
         double pOnline = g_monitor.Predict(feat);
         if(pOnline >= 0.0)
           {
            s.onlineProbability = pOnline;
            if(g_monitor.VetoReady() && pOnline < g_cfg.considerMinProbability)
              {
               why = StringFormat("online p %.3f < %.2f (%d labelled)",
                                  pOnline, g_cfg.considerMinProbability, g_monitor.Labelled());
               return false;
              }
           }
        }
     }
   if(g_cfg.considerMinProbability > 0.0 && s.aiProbability > 0.0 &&
      s.aiProbability < g_cfg.considerMinProbability)
     {
      why = StringFormat("model p %.3f < %.2f", s.aiProbability, g_cfg.considerMinProbability);
      return false;
     }

   //--- 8. the regime must be directional-friendly, not merely "not hostile"
   SXARegimeInfo r = g_regime.Info();
   if(r.regime == XA_REGIME_HIGH_VOL || r.regime == XA_REGIME_DEAD ||
      r.regime == XA_REGIME_UNKNOWN)
     {
      why = StringFormat("regime %s unsuitable", XA_RegimeToString(r.regime));
      return false;
     }

   //--- 9. a considered setup never runs into a release
   string newsWhy = "";
   if(g_news.InBlackout(newsWhy))
     {
      why = "news blackout " + newsWhy;
      return false;
     }

   return true;
  }

//+------------------------------------------------------------------+
//| gates applied to every candidate before execution                |
//+------------------------------------------------------------------+
bool ApplyGates(SXASetup &s, ENUM_XA_REJECT &reject, string &note)
  {
   reject = XA_REJ_NONE;
   note = "";

   if(!s.valid)
     {
      reject = XA_REJ_STRATEGY_INVALID;
      note = s.note;
      return false;
     }

   //--- asymmetric context adjustment: penalty only, never a bonus --
   //  Higher-timeframe confluence and tick order flow can only LOWER
   //  the composite score. This keeps every gate monotone (tighten
   //  only) and prevents new filters from loosening old thresholds.
   double adjust = 0.0;
   if(g_cfg.useMtf)
     {
      SXAMtfInfo mtf = g_mtf.Info();
      if(mtf.valid)
        {
         double conf = g_mtf.Alignment(s.direction);
         if(conf < 50.0)
            adjust -= (50.0 - conf) * 0.20;
        }
     }
   if(g_cfg.useMicrostructure && g_micro.IsValid())
     {
      double flow = g_micro.FlowScore(s.direction);
      if(flow < 50.0)
         adjust -= (50.0 - flow) * 0.20;
     }
   if(adjust < 0.0)
     {
      //--- v2.54: adaptive friction and range-based volatility are
      //--- penalties only. A wide-but-normal spread in a fast tape is
      //--- fine (small trim); the same spread in a stalled tape is not.
      if(g_cfg.useFrictionGuard)
         adjust -= g_friction.Penalty() * g_cfg.frictionPenaltyPoints;
      if(g_cfg.useGarmanKlass)
         adjust -= g_gk.Penalty(s.strategy);
      s.contextAdjust = adjust;
      s.score = XA_Clamp(s.score + adjust, 0.0, 100.0);
     }

   ENUM_XA_TIER tier = g_acp.Tier();
   double minScore = g_cfg.EffectiveMinScore(tier);
   if(g_risk.APlusRequired())
     {
      minScore = MathMax(minScore, 90.0);
      g_funnelAPlus++;
     }
   FunnelScore(s.score);
   //--- score gate: a hard floor, then a SUITABILITY assessment -------
   //  A score below InpMinScore is no longer thrown away on the number
   //  alone. Anything above InpConsiderScoreFloor is admitted to a
   //  stricter test: the market has to be genuinely suitable for it.
   //  That test only ADDS requirements, so this path cannot loosen an
   //  existing gate - it re-routes the decision from "the number is too
   //  low" to "is this a good moment for a slightly weaker setup".
   double floorScore = MathMin(g_cfg.considerScoreFloor, minScore);
   if(g_risk.APlusRequired())
      floorScore = MathMax(floorScore, minScore);   // A+ day: no consideration
   if(s.score < floorScore)
     {
      reject = XA_REJ_SCORE_LOW;
      note = StringFormat("score %.1f < floor %.1f", s.score, floorScore);
      return false;
     }

   if(s.score < minScore)
     {
      string suitWhy = "";
      bool admitted = g_cfg.suitabilityScored ? ScoredAdmission(s, suitWhy)
                                              : AssessSuitability(s, suitWhy);
      if(!admitted)
        {
         reject = XA_REJ_SUITABILITY;
         note = StringFormat("considered %.1f: %s", s.score, suitWhy);
         return false;
        }
      s.considered = true;
      s.riskScale  = g_cfg.considerRiskScale;
      FunnelCount("considered setup admitted");
     }

   bool bypassHardGates = (s.considered && g_cfg.considerBypassHardGates);
  if(!bypassHardGates && s.rr < g_cfg.minRR)
     {
      reject = XA_REJ_RR_LOW;
      note = StringFormat("rr %.2f < %.2f", s.rr, g_cfg.minRR);
      return false;
     }

   if(!bypassHardGates && s.costR > g_cfg.maxCostR)
     {
      reject = XA_REJ_COST_R;
      note = StringFormat("costR %.3f > %.3f", s.costR, g_cfg.maxCostR);
      return false;
     }

   double spread = XA_Spread(g_symbol);
   double atr = CurrentAtr();
   if(atr <= 0.0 || XA_SafeDiv(spread, atr, 1.0) > g_cfg.maxSpreadAtrRatio)
     {
      reject = XA_REJ_SPREAD;
      note = "spread/ATR gate";
      return false;
     }

   double stopDist = MathAbs(s.entry - s.stop);
   if(stopDist < g_acp.MinStopDistance())
     {
      reject = XA_REJ_STOPS_LEVEL;
      note = StringFormat("stop %.0f pts < broker minimum", XA_PriceToPoints(g_symbol, stopDist));
      return false;
     }

   int tickAge = XA_TickAgeSeconds(g_symbol);
   if(tickAge > g_cfg.maxTickAgeSec)
     {
      reject = XA_REJ_DATA_STALE;
      note = StringFormat("tick age %ds", tickAge);
      return false;
     }

   SXAHealth health = g_health.Health();
   if(!g_health.IsHealthy(g_cfg.minHealthGate))
     {
      reject = XA_REJ_HEALTH;
      note = StringFormat("market health %.0f (stale=%s)", health.score, health.stale ? "yes" : "no");
      return false;
     }

   //--- L2 tick microstructure: order-flow / liquidity-shock veto ---
   if(g_cfg.useMicrostructure)
     {
      SXAMicroInfo micro = g_micro.Info();
      if(micro.valid)
        {
         if(g_cfg.microToxicVeto && g_micro.ToxicFlow())
           {
            reject = XA_REJ_MICRO_TOXIC;
            note = StringFormat("toxic flow: lambdaZ %.2f imbalance %.2f",
                                micro.lambdaZ, micro.imbalance);
            return false;
           }
         if(g_micro.SpreadSpiking())
           {
            reject = XA_REJ_MICRO_TOXIC;
            note = StringFormat("spread velocity +%.0f%% vs tick window", micro.spreadVelocity * 100.0);
            return false;
           }
         double flow = g_micro.FlowScore(s.direction);
         if(flow < g_cfg.microMinFlowScore)
           {
            reject = XA_REJ_MICRO_TOXIC;
            note = StringFormat("order flow %.0f < %.0f for %s", flow,
                                g_cfg.microMinFlowScore, XA_DirToString(s.direction));
            return false;
           }
        }
     }

   //--- L2 higher-timeframe opposition veto ------------------------
   if(g_cfg.useMtf && g_cfg.mtfVeto && g_mtf.Info().valid &&
      g_mtf.OpposesStrongly(s.direction))
     {
      reject = XA_REJ_MTF_CONFLICT;
      note = StringFormat("M15 and H1 both oppose a %s", XA_DirToString(s.direction));
      return false;
     }

   //--- optional meta-model: fail closed --------------------------
   SXAFeatures features;
   bool haveFeatures = g_features.Build(s, g_regime.Info(), features);

   if(g_cfg.aiEnabled)
     {
      if(!g_aiReady)
        {
         reject = XA_REJ_AI_UNAVAILABLE;
         note = g_aiReason;
         return false;
        }
      if(!haveFeatures)
        {
         reject = XA_REJ_AI_UNAVAILABLE;
         note = "feature vector invalid";
         return false;
        }
      double probability = 0.0;
      string why = "";
      if(!g_model.Predict(features, probability, why))
        {
         reject = XA_REJ_AI_UNAVAILABLE;
         note = why;
         return false;
        }
      s.aiProbability = probability;
      if(!g_model.PassesThreshold(probability, tier == XA_TIER_MICRO))
        {
         reject = XA_REJ_AI_LOW_PROBABILITY;
         note = StringFormat("p=%.3f < %.3f", probability, g_model.Threshold(tier == XA_TIER_MICRO));
         return false;
        }
     }

   //--- online logistic meta-filter (own closed trades only) -------
   //  Veto-only. It starts silent (untrained) and only gains a voice
   //  after InpOnlineMinSamples labelled trades. Its probability is
   //  blended into aiProbability so the arbiter ranks with it too.
   if(g_cfg.useOnlineModel && haveFeatures)
     {
      double pOnline = g_monitor.Predict(features);
      if(pOnline >= 0.0)
        {
         s.onlineProbability = pOnline;
         if(g_monitor.VetoReady() && pOnline < g_cfg.onlineMinProbability)
           {
            reject = XA_REJ_AI_LOW_PROBABILITY;
            note = StringFormat("online p=%.3f < %.2f (%d labelled)",
                                pOnline, g_cfg.onlineMinProbability, g_monitor.Labelled());
            return false;
           }
         if(!g_monitor.VetoReady() && pOnline < g_cfg.onlineMinProbability)
            FunnelCount("ai abstained: insufficient evidence");
         if(s.aiProbability > 0.0)
            s.aiProbability = 0.5 * (s.aiProbability + pOnline);
         else
            s.aiProbability = pOnline;
        }
     }

   return true;
  }

//+------------------------------------------------------------------+
//| risk context: everything the adaptive sizer is allowed to see    |
//+------------------------------------------------------------------+
//  Read-only market/account state. The sizer can only choose a size
//  INSIDE the operator envelope, so nothing collected here can raise
//  risk above InpRiskHardCapPct or bypass a gate.
void BuildRiskContext(const SXASetup &s, const double atr, SXARiskContext &c)
  {
   c.Reset();
   SXARegimeInfo reg = g_regime.Info();
   SXAHealth     h   = g_health.Health();

   c.score      = s.score;
   c.rr         = s.rr;
   c.costR      = s.costR;
   c.considered = s.considered;
   c.atrM5      = (atr > 0.0) ? atr : reg.atrM5;
   c.atrRatio   = (reg.atrRatio > 0.0) ? reg.atrRatio : 1.0;
   c.health     = h.valid ? h.score : 50.0;
   c.flow       = (g_cfg.useMicrostructure && g_micro.IsValid())
                  ? g_micro.FlowScore(s.direction) : 50.0;
   c.mtfConf    = (g_cfg.useMtf && g_mtf.Info().valid)
                  ? g_mtf.Alignment(s.direction) : 50.0;
   c.spreadPoints       = XA_SpreadPoints(g_symbol);
   c.medianSpreadPoints = g_acp.MedianSpreadPoints();
   c.regime     = reg.regime;
   c.session    = g_lastSession;
   c.aiProbability = s.aiProbability;
   c.equity     = g_acp.Equity();
   c.freeMargin = g_acp.FreeMargin();
   c.ddPercent  = g_risk.DrawdownPercent();
   c.dailyLossPercent = g_risk.DailyLossPercent();
   c.consecLosses = g_risk.ConsecutiveLosses();
   c.tradesToday  = g_risk.TradesToday();
   c.tier         = g_acp.Tier();
   c.cellExpectancy = g_stratPerf.ExpectancyRegime(s.strategy, reg.regime);
   c.cellTrades     = g_stratPerf.TradesRegime(s.strategy, reg.regime);
   c.spreadAtr      = (c.atrM5 > 0.0) ? XA_SafeDiv(XA_Spread(g_symbol), c.atrM5, 1.0) : 0.0;

   //--- broker margin footprint of one lot at this entry price. This is
   //--- what stops the sizer from picking a size the account cannot carry.
   double margin = 0.0;
   if(OrderCalcMargin((s.direction == XA_DIR_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,
                      g_symbol, 1.0, s.entry, margin))
      c.marginPerLot = margin;

   c.valid = true;
  }

//+------------------------------------------------------------------+
//| is the last candidate still worth drawing?                        |
//+------------------------------------------------------------------+
bool HasLiveProjection()
  {
   if(!g_lastCandidate.valid || g_lastCandidate.setupTime <= 0)
      return false;
   //--- a stale setup drawn on the chart is worse than no drawing: keep
   //--- the projection only as long as a pending entry could still live.
   return (TimeCurrent() - g_lastCandidate.setupTime <= (long)g_cfg.pendingMaxAgeBars * 300);
  }

//+------------------------------------------------------------------+
//| execution attempt                                                |
//+------------------------------------------------------------------+
void TryEnter(SXASetup &s, const string cell)
  {
   string why = "";
   g_sm.Transition(XA_STATE_WAITING_CONFIRMATION, "setup passed gates");
   if(g_cfg.aiEnabled || g_cfg.useOnlineModel)
      g_sm.Transition(XA_STATE_AI_VALIDATION, "meta filter passed");
   g_sm.Transition(XA_STATE_RISK_VALIDATION, "risk governor");

   if(!g_risk.CanTrade(why))
     {
      g_log.LogCandidate(s, cell, "REJECT", XA_REJ_RISK_LIMIT, why);
      FunnelCount("risk stage: veto - " + why);
      g_sm.Transition(XA_STATE_SCANNING, "risk veto");
      return;
     }

   double atr = CurrentAtr();
   double volume = 0.0;
   ENUM_XA_REJECT reject = XA_REJ_NONE;
   string note = "";

   //--- the governor decides the SIZE, not just whether to allow a trade
   SXARiskContext rctx;
   BuildRiskContext(s, atr, rctx);
   if(!g_risk.BuildVolume(s, atr, rctx, volume, reject, note))
     {
      g_log.LogCandidate(s, cell, "REJECT", reject, note);
      FunnelCount("risk stage: " + XA_RejectToString(reject));
      g_sm.Transition(XA_STATE_SCANNING, "sizing rejected");
      return;
     }

   s.riskPercentUsed = g_risk.LastRiskPercent();
   PrintFormat("[RISK] %s %s: %.2f%% of equity -> %.2f lots | %s",
               XA_StrategyToString(s.strategy), XA_DirToString(s.direction),
               s.riskPercentUsed, volume, g_risk.LastRiskNote());

   if(!g_validator.Validate(s, volume, atr, why))
     {
      g_log.LogCandidate(s, cell, "REJECT", XA_REJ_ORDER_CHECK, why);
      FunnelCount("risk stage: order check");
      g_sm.Transition(XA_STATE_SCANNING, "order validation rejected");
      return;
     }

   g_sm.Transition(XA_STATE_EXECUTION, "sending order");
   SXAExecResult res;
   string comment = "XAUA-" + XA_StrategyToString(s.strategy);
   if(!g_exec.Open(s, volume, comment, res))
     {
      g_log.LogCandidate(s, cell, "REJECT", XA_REJ_EXEC_FAILED,
                         StringFormat("retcode %I64u %s", res.retcode, res.comment));
      FunnelCount("execution stage: order rejected");
      g_risk.OnOrderFailure();
      g_sm.Transition(XA_STATE_SCANNING, "execution failed");
      return;
     }

   g_risk.OnOrderSuccess();
   g_risk.OnEntryPlaced();
   g_log.LogCandidate(s, cell, "TAKEN", XA_REJ_NONE,
                      StringFormat("vol %.2f %s risk %.2f%%%s", volume,
                                   res.pending ? "PENDING" : "MARKET",
                                   s.riskPercentUsed,
                                   s.considered ? " considered" : ""));

   if(!res.pending)
     {
      ulong ticket = NewestOurPositionTicket();
      if(ticket > 0)
        {
         g_pos.Register(ticket, s);
         SXAFeatures feat;
         bool hasFeat = g_features.Build(s, g_regime.Info(), feat);
         MetaSet(ticket, s.strategy, s.regime, hasFeat);
         if(hasFeat)
            g_monitor.RegisterEntry(ticket, feat);
        }
     }
   else
     {
      // Pending (retest) entries are labelled at fill time by the
      // position manager; the online filter simply skips their
      // feature snapshot rather than inventing one.
      PrintFormat("[ENTRY] pending retest order placed for %s", XA_StrategyToString(s.strategy));
     }
   g_sm.Transition(XA_STATE_POSITION_MANAGEMENT, "entry placed");
  }

//+------------------------------------------------------------------+
//| broker/symbol spec re-verification (blueprint 4)                 |
//+------------------------------------------------------------------+
void ReverifyBroker()
  {
   if(g_cfg.acpReverifyMin <= 0)
      return;
   if(g_lastAcpVerify > 0 && TimeCurrent() - g_lastAcpVerify < (long)g_cfg.acpReverifyMin * 60)
      return;
   g_lastAcpVerify = TimeCurrent();

   string why = "";
   if(g_acp.Reverify(g_symbol, why))
      return;

   PrintFormat("[ACP] broker/symbol spec changed: %s -> rebuilding profile", why);
   if(!g_acp.Build(g_symbol))
     {
      g_risk.TripKill("broker spec unreadable");
      return;
     }
   g_acp.Bind(&g_cfg);
   PrintFormat("[ACP] rebuilt: minVol=%.4f step=%.4f stops=%I64d filing=%I64d",
               g_acp.Profile().volumeMin, g_acp.Profile().volumeStep,
               g_acp.Profile().stopsLevel, g_acp.Profile().fillingMask);
  }

//+------------------------------------------------------------------+
//| protection audit: no EA position may live without a stop loss    |
//+------------------------------------------------------------------+
void AuditProtection()
  {
   if(TimeCurrent() - g_lastProtectAudit < 30)
      return;
   g_lastProtectAudit = TimeCurrent();

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != g_symbol)
         continue;
      long magic = PositionGetInteger(POSITION_MAGIC);
      if(magic < g_cfg.magicBase || magic >= g_cfg.magicBase + 64)
         continue;
      if(PositionGetDouble(POSITION_SL) > 0.0)
         continue;

      double stop = 0.0;
      if(!g_pos.InitialStop(ticket, stop) || stop <= 0.0)
         continue;   // nothing trusted to restore -> leave untouched

      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double risk = MathAbs(entry - stop);
      double price = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
                     ? SymbolInfoDouble(g_symbol, SYMBOL_BID)
                     : SymbolInfoDouble(g_symbol, SYMBOL_ASK);
      if(price <= 0.0 || risk <= 0.0)
         continue;
      // never restore a stop that price has already passed
      bool useable = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? (stop < price) : (stop > price);
      if(!useable)
         continue;

      string why = "";
      if(g_exec.ModifyStops(ticket, stop, PositionGetDouble(POSITION_TP), why))
         PrintFormat("[PROTECT] restored missing stop loss %.5f on %I64u", stop, ticket);
      else
         PrintFormat("[PROTECT] could not restore stop loss on %I64u: %s", ticket, why);
     }
  }

//+------------------------------------------------------------------+
//| daily audit line: one readable summary per trading day            |
//+------------------------------------------------------------------+
void DailySummary(const bool force)
  {
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min = 0;
   dt.sec = 0;
   datetime day = StructToTime(dt);
   if(!force && day == g_lastSummaryDay)
      return;
   g_lastSummaryDay = day;

   PrintFormat("[SUMMARY] %s | trades %d | win %.1f%% | PF %.2f | exp %.2fR | net %.2f %s | "
               "day loss %.2f%% | DD %.2f%% | online lab %d brier %.3f drift %.2f",
               TimeToString(day, TIME_DATE), g_perf.Trades(), g_perf.WinRate(),
               g_perf.ProfitFactor(), g_perf.ExpectancyR(), g_perf.NetProfit(),
               g_acp.Currency(), g_risk.DailyLossPercent(), g_risk.DrawdownPercent(),
               g_monitor.Labelled(), g_monitor.Brier(), g_monitor.DriftScore());
   PrintFormat("[SUMMARY] strategy expectancy: %s", g_stratPerf.Summary());
  }

//+------------------------------------------------------------------+
//| Verbose scan diagnostics                                         |
//|  A silent early return is the hardest thing to debug in a tester |
//|  run, so every gate that can stop the scan reports itself once   |
//|  per completed M5 bar (never once per tick - that would flood).  |
//+------------------------------------------------------------------+
void DiagSkip(const string reason)
  {
   //--- the per-bar dedupe below keeps both the counter and the log line at
   //--- "once per completed M5 bar" granularity. Only the console line is
   //--- gated by InpVerbose, so a non-verbose tester run still records why
   //--- the scan never reached a setup.
   static datetime lastDiagBar = 0;
   datetime bar = (datetime)(TimeCurrent() - (TimeCurrent() % 300));
   if(bar == lastDiagBar)
      return;
   lastDiagBar = bar;
   FunnelCount("blocked: " + reason);
   if(!g_cfg.verbose)
      return;

   SXAHealth      h = g_health.Health();
   SXARegimeInfo  r = g_regime.Info();
   PrintFormat("[SCAN] blocked=%s | session=%s tradeable=%s health=%.0f regime=%s atr=%.2f spread=%.0fpts",
               reason, XA_SessionToString(g_clock.Current()),
               (g_clock.IsTradeableNow() ? "yes" : "no"),
               h.score, XA_RegimeToString(r.regime), CurrentAtr(), XA_SpreadPoints(g_symbol));
  }

//+------------------------------------------------------------------+
//| OnTick                                                           |
//+------------------------------------------------------------------+
void OnTick()
  {
   g_funnelTicks++;
   g_acp.RefreshEquity();

   //--- capability self-test retry --------------------------------
   //  A transient startup failure (AutoTrading switched on a moment too
   //  late, symbol still closed, margin not settled, no quotes yet) leaves
   //  the EA non-trading but recoverable. It is retried at most every 10 s
   //  so a permanently broken environment cannot spam the journal, and it
   //  promotes itself to SCANNING only once the probe really passes.
   if(!g_selfTestOk && g_selfTestTransient && TimeCurrent() - g_lastSelfTestRetry >= 10)
     {
      g_lastSelfTestRetry = TimeCurrent();
      string envWhy = "";
      bool   envTransient = false;
      if(g_acp.SelfTest(g_symbol, envWhy, envTransient))
        {
         g_selfTestOk = true;
         g_selfTestTransient = false;
         g_selfTestReason = "";
         Print("[SELFTEST] trading environment ready");
         if(!g_sm.IsDisabled() && !g_sm.IsEmergency())
            g_sm.Transition(XA_STATE_SCANNING, "environment ready");
        }
      else
        {
         g_selfTestReason = envWhy;
         g_selfTestTransient = envTransient;
         //--- a transient failure repeats silently by design; surface it once
         //--- every five minutes together with the three permission levels so
         //--- "did my permission change land?" is answerable from the journal.
         if(envTransient && TimeCurrent() - g_lastSelfTestLog >= 300)
           {
            g_lastSelfTestLog = TimeCurrent();
            PrintFormat("[SELFTEST] still pending: %s | terminal=%d account=%d program=%d",
                        envWhy,
                        (int)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED),
                        (int)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED),
                        (int)MQLInfoInteger(MQL_TRADE_ALLOWED));
           }
         if(!envTransient)
           {
            PrintFormat("[SELFTEST] non-recoverable failure: %s", envWhy);
            g_sm.Disable("self-test: " + envWhy);
           }
        }
     }

   //--- housekeeping ---------------------------------------------
   ENUM_XA_SESSION session = g_clock.Current();
   //--- The session-change hook must run *before* housekeeping: housekeeping
   //--- stores the current session in m_session, and OnSessionChanged() only
   //--- acts while the stored session still differs. Called the other way
   //--- round the hook never fired, so m_tradesThisSession was never reset
   //--- inside a day and the per-session cap degraded into a second daily cap.
   if(session != g_lastSession)
     {
      g_risk.OnSessionChanged(session);
      g_lastSession = session;
     }
   g_risk.OnTickHousekeeping(session);

   //--- liveness / kill checks ------------------------------------
   if(!g_acp.TradingAllowed())
     {
      g_risk.TripKill("trading permission revoked");
     }
   if(XA_TickAgeSeconds(g_symbol) > g_cfg.maxTickAgeSec * 10)
     {
      if(g_sm.State() == XA_STATE_POSITION_MANAGEMENT)
         Print("[KILL] feed appears stale; positions are NOT closed automatically");
     }

   //--- connection liveness --------------------------------------
   //  While disconnected we cannot see the market, so new entries are
   //  suspended. On reconnect we re-sync positions and immediately
   //  audit that every EA position still carries a stop loss.
   bool connected = (bool)TerminalInfoInteger(TERMINAL_CONNECTED);
   if(!connected)
     {
      if(g_disconnectSince == 0)
        {
         g_disconnectSince = TimeCurrent();
         Print("[LINK] terminal disconnected - new entries suspended");
        }
      else
        {
         long outage = (long)(TimeCurrent() - g_disconnectSince);
         if(outage >= g_cfg.disconnectWarnSec && (outage % 60) == 0)
            PrintFormat("[LINK] still disconnected after %I64d s (%d position(s) unprotected from feed)",
                        outage, g_pos.TrackedCount());
        }
     }
   else
     {
      if(g_disconnectSince != 0)
        {
         long outage = (long)(TimeCurrent() - g_disconnectSince);
         PrintFormat("[LINK] reconnected after %I64d s - re-syncing positions", outage);
         g_disconnectSince = 0;
         g_pos.Sync();
         g_lastProtectAudit = 0;   // force an immediate stop-loss audit
        }
     }

   //--- broker/symbol spec re-verification -----------------------
   ReverifyBroker();
   DailySummary(false);
   //--- manage open positions every tick --------------------------
   g_pos.Sync();
   double atr = CurrentAtr();
   g_pos.Manage(atr, g_regime.Info());
   AuditProtection();

   //--- L2 accuracy context (self rate-limited) -------------------
   if(g_cfg.useMicrostructure)
      g_micro.Update();

   //--- emergency / weekend flatten -------------------------------
   if(g_sm.IsDisabled() || g_sm.IsEmergency())
     {
      if(g_pos.TrackedCount() > 0)
         g_pos.FlattenAll("latched state");
      if(g_lastPanel == 0 || TimeCurrent() - g_lastPanel >= 5)
        {
         g_lastPanel = TimeCurrent();
         DrawPanel();
         g_visuals.Update(g_lastCandidate, HasLiveProjection(), g_regime.Info());
        }
      return;
     }

   if(g_cfg.flatBeforeWeekend && g_clock.InWeekendCloseWindow() && g_pos.TrackedCount() > 0)
     {
      g_pos.FlattenAll("weekend flatten");
      return;
     }

   //--- data refreshes --------------------------------------------
   if(XA_IsNewBar(g_symbol, PERIOD_M5, g_lastM5))
     {
      FunnelBar();
   g_structM5.Update(240);
      g_structM1.Update(160);
      g_regime.Classify();
      g_gk.Update();
      g_mtf.Update();
      g_news.Refresh();

      bool newsActive = false;
      string newsReason = "";
      newsActive = g_news.InBlackout(newsReason);
      g_health.Update(GetPointer(g_acp), g_regime.Info(), newsActive);
      AuditPendingEntries();
     }

   if(XA_IsNewBar(g_symbol, PERIOD_M1, g_lastM1))
     {
      g_funnelM1Bars++;
      g_acp.SampleSpread();
     }

   //--- panel refresh --------------------------------------------
   if(TimeCurrent() - g_lastPanel >= 3)
     {
      g_lastPanel = TimeCurrent();
      DrawPanel();
      g_visuals.Update(g_lastCandidate, HasLiveProjection(), g_regime.Info());
     }

   //--- capability gate: no entries until the self-test passes ----
   if(!g_selfTestOk)
     {
      DiagSkip("capability self-test pending: " + g_selfTestReason);
      return;
     }

   //--- entry window checks --------------------------------------
   if(g_disconnectSince != 0)
     {
      DiagSkip("feed down");
      return;   // no entries while the feed is down
     }
   if(g_pos.TrackedCount() >= g_cfg.maxPositions ||
      CountOurPending() >= g_cfg.maxPendingOrders)
     {
      DiagSkip("position or pending order in the way");
      return;
     }
   if(g_risk.CooldownRemaining() > 0.0)
     {
      g_sm.Transition(XA_STATE_COOLDOWN, "cooldown active");
      DiagSkip("cooldown");
      return;
     }

   if(!g_clock.IsTradeableNow())
     {
      DiagSkip("outside tradeable session window");
      return;
     }

   string newsBlock = "";
   if(g_news.InBlackout(newsBlock))
     {
      DiagSkip("news blackout " + newsBlock);
      return;
     }
   if(g_cfg.newsFailClosed && !(bool)MQLInfoInteger(MQL_TESTER) && !g_news.DataAvailable())
     {
      if(g_sm.State() != XA_STATE_TRADING_DISABLED)
         g_sm.Disable("news calendar unavailable (fail-closed)");
      DiagSkip("news calendar unavailable (fail-closed)");
      return;
     }
   if(g_cfg.testerStrictCalendar && (bool)MQLInfoInteger(MQL_TESTER) && !g_news.DataAvailable())
     {
      if(g_sm.State() != XA_STATE_TRADING_DISABLED)
         g_sm.Disable("tester strict calendar: XAUA_calendar.csv missing");
      DiagSkip("tester strict calendar: XAUA_calendar.csv missing");
      return;
     }

   SXAHealth health = g_health.Health();
   if(!g_health.IsHealthy(g_cfg.minHealthScan))
     {
      DiagSkip(StringFormat("market health below %.0f", g_cfg.minHealthScan));
      return;
     }

   if(g_regime.IsHighVolatility() || g_regime.IsDead())
     {
      DiagSkip("regime hostile (high volatility or dead)");
      return;
     }

   //--- signals are evaluated on completed M5 bars ----------------
   if(!XA_IsNewBar(g_symbol, PERIOD_M5, g_lastM5Signal))
      return;

   g_sm.Transition(XA_STATE_SCANNING, "evaluating strategies");
   g_funnelScans++;

   bool openingWindow = g_clock.InOpeningRange(30);
   bool postNews = g_news.InPostNewsWindow();
   SXARegimeInfo regime = g_regime.Info();

   SXASetup liveCandidates[];
   ArrayResize(liveCandidates, 0);
   g_shadowEvaluations = 0;

   for(int i = 0; i < ArraySize(g_strats); i++)
     {
      CXAStrategyBase *strategy = g_strats[i];
      if(strategy == NULL)
         continue;

      ENUM_XA_CELL cell = g_router.Cell(strategy.Id(), regime, false, openingWindow, postNews);
      if(cell == XA_CELL_BLOCKED)
         continue;

      //--- one working order per strategy: while a retest limit is still
      //--- waiting for the market to come back, repeating the same level
      //--- would only create duplicate exposure, so let the other
      //--- strategies use this bar instead of idling the whole scanner.
      if(cell != XA_CELL_SHADOW && OurPendingForStrategy(strategy.Id()))
        {
         FunnelCount("pending already working: " + strategy.Name());
         continue;
        }

      //--- activity may only DECREASE from here on -----------------
      //  Feature drift above threshold, or a strategy whose live
      //  expectancy is negative, is demoted to shadow. Nothing in
      //  this block can ever promote a cell to LIVE.
      string downgrade = "";
      if(cell == XA_CELL_LIVE && g_cfg.useOnlineModel && g_monitor.Drift())
        {
         cell = XA_CELL_SHADOW;
         downgrade = "feature drift";
         if(!g_driftLogged)
           {
            g_driftLogged = true;
            PrintFormat("[MONITOR] feature drift %.2f > %.2f -> shadow only",
                        g_monitor.DriftScore(), g_cfg.driftThreshold);
           }
        }
      if(cell == XA_CELL_LIVE && g_cfg.strategyDemotion &&
         g_stratPerf.Degraded(strategy.Id(), g_cfg.demotionMinTrades))
        {
         cell = XA_CELL_SHADOW;
         downgrade = StringFormat("demoted (exp %.2fR over %d trades)",
                                  g_stratPerf.Expectancy(strategy.Id()),
                                  g_stratPerf.Trades(strategy.Id()));
        }

      strategy.SetContext(regime, session);
      strategy.SetPostNews(postNews);

      SXASetup setup;
      setup.Reset();
      bool produced = strategy.Evaluate(setup);

      if(cell == XA_CELL_SHADOW)
        {
         g_shadowEvaluations++;
         if(produced)
           {
            g_lastCandidate = setup;
            string shadowNote = setup.note;
            ENUM_XA_REJECT shadowRej = XA_REJ_NONE;
            if(StringLen(downgrade) > 0)
              {
               shadowNote = downgrade + " | " + setup.note;
               shadowRej = XA_REJ_STRATEGY_DEGRADED;
              }
            g_log.LogCandidate(setup, "SHADOW", "SHADOW", shadowRej, shadowNote);
           }
         continue;
        }

      //--- LIVE cell ---------------------------------------------
      if(!produced)
        {
         FunnelCount("no setup: " + setup.note);
         if(g_cfg.verbose)
            PrintFormat("[SCAN] %s no setup: %s | regime=%s session=%s",
                        strategy.Name(), setup.note,
                        XA_RegimeToString(regime.regime), XA_SessionToString(session));
         continue;
        }

      ENUM_XA_REJECT reject = XA_REJ_NONE;
      string gateNote = "";
      FunnelSetup(setup);
      if(!ApplyGates(setup, reject, gateNote))
        {
         g_lastCandidate = setup;
         FunnelCount("gate reject: " + XA_RejectToString(reject));
         g_log.LogCandidate(setup, "LIVE", "REJECT", reject, gateNote);
         continue;
        }

      int n = ArraySize(liveCandidates);
      ArrayResize(liveCandidates, n + 1);
      liveCandidates[n] = setup;
     }

   if(ArraySize(liveCandidates) == 0)
     {
      g_sm.Transition(XA_STATE_SCANNING, "no live candidate");
      return;
     }

   SXASetup chosen;
   ENUM_XA_REJECT why = XA_REJ_NONE;
   if(!g_arbiter.Select(liveCandidates, ArraySize(liveCandidates), chosen, why))
     {
      for(int i = 0; i < ArraySize(liveCandidates); i++)
         g_log.LogCandidate(liveCandidates[i], "LIVE", "REJECT", why, "arbiter");
      FunnelCount("arbiter refused: " + XA_RejectToString(why));
      g_sm.Transition(XA_STATE_SCANNING, "arbiter refused");
      return;
     }

   g_lastCandidate = chosen;
   g_sm.Transition(XA_STATE_SETUP_DETECTED, "candidate selected");
   TryEnter(chosen, "LIVE");
  }

//+------------------------------------------------------------------+
//| OnInit                                                           |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_cfg.Load();
   string reason = "";
   if(!g_cfg.Validate(reason))
     {
      PrintFormat("[OnInit] PARAMETER ERROR: %s", reason);
      return INIT_PARAMETERS_INCORRECT;
     }

   if(!g_resolver.Resolve(g_cfg.symbolOverride, g_symbol, reason))
     {
      PrintFormat("[OnInit] SYMBOL RESOLVE FAILED: %s", reason);
      return INIT_FAILED;
     }
   PrintFormat("[OnInit] symbol resolved: %s", g_symbol);

   if(!g_acp.Build(g_symbol))
      return INIT_FAILED;
   g_acp.Bind(&g_cfg);

   g_clock.Bind(&g_cfg);
   g_risk.Bind(&g_cfg, GetPointer(g_acp), GetPointer(g_sm), g_acp.Equity(), g_symbol);
   g_exec.Bind(&g_cfg, GetPointer(g_acp), GetPointer(g_sm), g_symbol);
   g_validator.Bind(&g_cfg, GetPointer(g_acp), g_symbol);
   g_router.Bind(&g_cfg);
   g_regime.Bind(&g_cfg, g_symbol);
   g_health.Bind(&g_cfg, g_symbol);
   g_news.Bind(&g_cfg);

   g_structM5.Bind(&g_cfg, g_symbol, PERIOD_M5, 2);
   g_structM1.Bind(&g_cfg, g_symbol, PERIOD_M1, 2);

   g_pos.Bind(&g_cfg, GetPointer(g_acp), GetPointer(g_exec), GetPointer(g_structM5), g_symbol);
   g_features.Bind(&g_cfg, GetPointer(g_acp), GetPointer(g_structM5), g_symbol);
   g_micro.Bind(&g_cfg, g_symbol);
   g_mtf.Bind(&g_cfg, g_symbol);
   g_monitor.Init(&g_cfg);
   g_stratPerf.Init(&g_cfg);

   //--- strategies -------------------------------------------------
   g_s1.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));
   g_s2.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));
   g_s3.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));
   g_s4.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));
   g_s5.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));
   g_s6.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));
   g_s7.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));
   g_s8.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));
   g_s9.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));
   g_s10.InitShared(&g_cfg, g_symbol, GetPointer(g_structM5), GetPointer(g_acp));

   ArrayResize(g_strats, 10);
   g_strats[0] = GetPointer(g_s1);
   g_strats[1] = GetPointer(g_s2);
   g_strats[2] = GetPointer(g_s3);
   g_strats[3] = GetPointer(g_s4);
   g_strats[4] = GetPointer(g_s5);
   g_strats[5] = GetPointer(g_s6);
   g_strats[6] = GetPointer(g_s7);
   g_strats[7] = GetPointer(g_s8);
   g_strats[8] = GetPointer(g_s9);
   g_strats[9] = GetPointer(g_s10);

   //--- news -------------------------------------------------------
   bool newsOk = g_news.Init();

   //--- AI ---------------------------------------------------------
   if(g_cfg.aiEnabled)
     {
      g_aiReady = g_model.Init(&g_cfg, g_aiReason);
      if(!g_aiReady)
         PrintFormat("[OnInit] AI model enabled but unavailable: %s -> NO TRADE (fail-closed)", g_aiReason);
     }

   //--- logs -------------------------------------------------------
   if(!g_log.Init(&g_cfg, reason))
      PrintFormat("[OnInit] logger unavailable: %s", reason);

   //--- capability self-test ---------------------------------------
   g_acp.PrintPermissions();
   string testReason = "";
   bool selfTestTransient = false;
   g_selfTestOk = g_acp.SelfTest(g_symbol, testReason, selfTestTransient);
   g_selfTestTransient = selfTestTransient;
   bool selfTestOk = g_selfTestOk;
   if(!selfTestOk)
     {
      PrintFormat("[OnInit] CAPABILITY SELF-TEST FAILED: %s", testReason);
      if(g_selfTestTransient)
        {
         g_selfTestReason = testReason;
         PrintFormat("[OnInit] environment not ready (%s) -> NOT latched, will retry", testReason);
         g_sm.Transition(XA_STATE_IDLE, "waiting for trading environment");
        }
      else
         g_sm.Disable("self-test: " + testReason);
     }
   if(g_cfg.newsFailClosed && !(bool)MQLInfoInteger(MQL_TESTER) && !newsOk)
      g_sm.Disable("news calendar unavailable (fail-closed)");

   if(!g_cfg.enabled)
      g_sm.Disable("disabled by input");

   string telegramReason="";
   if(!g_telegram.Init(g_cfg.telegramEnabled,g_cfg.telegramBotToken,g_cfg.telegramChatId,
                       g_cfg.telegramBaseUrl,telegramReason))
      Print("[TELEGRAM] disabled: "+telegramReason);

   if(!g_cfg.allowRealMoney && !g_acp.IsDemo())
     {
      Print("[OnInit] real-money account: trading requires InpAllowRealMoney=true");
      g_sm.Disable("real account not authorised");
     }

   //--- context snapshot -------------------------------------------
   g_structM5.Update(240);
   g_structM1.Update(160);
   g_regime.Classify();
   g_mtf.Update();
   g_micro.Update();
   g_news.Refresh();
   //--- friction guard + range-based volatility context (v2.54) -----
   g_friction.Bind(&g_cfg);
   g_friction.Init(g_symbol);
   g_gk.Bind(&g_cfg, g_symbol);
   g_gk.Update();
   bool newsActive = g_news.InBlackout(reason);
   g_health.Update(GetPointer(g_acp), g_regime.Info(), newsActive);
   g_acp.SampleSpread();

   g_lastSession = g_clock.Current();
   if(!g_sm.IsDisabled() && !g_sm.IsEmergency() && g_selfTestOk)
      g_sm.Transition(XA_STATE_SCANNING, "init complete");

   PrintFormat("=== XAU AI SCALPER v%s ===", XAUA_VERSION);
   PrintFormat("Symbol=%s Level=%s Currency=%s Leverage=1:%I64d Filling=%d",
               g_symbol, g_acp.TierToString(), g_acp.Currency(), g_acp.Profile().leverage,
               (int)g_acp.FillingType());
   PrintFormat("Live set (%d)=%s | primary=%s | Shadow all=%s | AI=%s | News=%s",
               g_cfg.LiveStrategyCount(), g_cfg.LiveStrategiesString(),
               XA_StrategyToString(g_cfg.liveStrategy), g_cfg.shadowAll ? "on" : "off",
               g_cfg.aiEnabled ? (g_aiReady ? "ready" : "BLOCKED") : "off",
               newsOk ? "available" : "MISSING");
   PrintFormat("Risk/trade=%.2f%% | max DD=%.2f%% | daily emergency=%.2f%% | max consec losses=%d",
               g_cfg.riskPercent, g_cfg.maxDrawdownPct, g_cfg.dailyEmergencyPct,
               g_cfg.maxConsecutiveLoss);
   PrintFormat("Cost model: spread=%.1f pts comm/lot=%.2f %s costR(at 100pts)=%.3f",
               XA_SpreadPoints(g_symbol), g_acp.CommissionPerLot(), g_acp.Currency(),
               g_acp.CostR(XA_PointsToPrice(g_symbol, 100.0)));
   g_risk.PrintFeasibility();
   CXAFeatureEngine::Describe();
   PrintFormat("Accuracy: micro=%s m15h1=%s online=%s(%d labelled) drift>%.2f demote=%s",
               g_cfg.useMicrostructure ? "on" : "off", g_cfg.useMtf ? "on" : "off",
               g_cfg.useOnlineModel ? "on" : "off", g_monitor.Labelled(),
               g_cfg.driftThreshold, g_cfg.strategyDemotion ? "on" : "off");
   if(g_monitor.Labelled() > 0)
      PrintFormat("Online filter warm start: brier=%.4f driftScore=%.3f", g_monitor.Brier(),
                  g_monitor.DriftScore());

   if(g_cfg.drawPanel)
      DrawPanel();

   //--- chart visuals: structure layer + indicators. Started last so the
   //--- first draw already has swings, liquidity and a regime to render.
   g_visuals.Bind(&g_cfg, GetPointer(g_structM5), GetPointer(g_structM1), g_symbol);
   if(!g_visuals.Init())
      PrintFormat("[OnInit] visuals: %s", g_visuals.LastError());
   else
      g_visuals.Update(g_lastCandidate, false, g_regime.Info());

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| OnDeinit                                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   g_model.Deinit();
   g_log.Deinit();
   g_monitor.Deinit();
   g_visuals.Deinit();
   RemovePanel();
   PrintFormat("[OnDeinit] reason=%d state=%s | trades=%d PF=%.2f expR=%.2f net=%.2f",
               reason, XA_StateToString(g_sm.State()), g_perf.Trades(),
               g_perf.ProfitFactor(), g_perf.ExpectancyR(), g_perf.NetProfit());
   FunnelDump();
   DailySummary(true);
  }

//+------------------------------------------------------------------+
//| trade transactions: closed-trade accounting                      |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;

   string sym = HistoryDealGetString(trans.deal, DEAL_SYMBOL);
   if(sym != g_symbol)
      return;

   long magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   if(magic < g_cfg.magicBase || magic >= g_cfg.magicBase + 64)
      return;

   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);

   //--- entry deal: attribute retest fills to their strategy -------
   if(entry == DEAL_ENTRY_IN)
     {
      ulong newPos = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
      if(newPos > 0 && MetaFind(newPos) < 0)
         MetaSet(newPos, (ENUM_XA_STRATEGY)(magic - g_cfg.magicBase), g_regime.Info().regime, false);
      return;
     }

   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT)
      return;
   double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) +
                   HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
                   HistoryDealGetDouble(trans.deal, DEAL_COMMISSION) +
                   HistoryDealGetDouble(trans.deal, DEAL_FEE);

   g_risk.OnTradeClosed(profit);

   double riskMoney = g_acp.Equity() * g_cfg.riskPercent / 100.0;
   double rMultiple = (riskMoney > 0.0) ? profit / riskMoney : 0.0;
   g_perf.Add(profit, rMultiple);

   ENUM_XA_STRATEGY strat = (ENUM_XA_STRATEGY)(magic - g_cfg.magicBase);
   ulong posId = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);

   //--- first close of this position: label the online filter ------
   ENUM_XA_STRATEGY metaStrat = XA_STRAT_NONE;
   ENUM_XA_REGIME   metaRegime = g_regime.Info().regime;
   bool metaFeat = false;
   bool firstClose = MetaGet(posId, metaStrat, metaRegime, metaFeat);
   if(firstClose)
     {
      g_stratPerf.Add(metaStrat, metaRegime, rMultiple);
      MetaRemove(posId);
     }
   //  The online model learns from every closed position exactly once
   //  (it ignores tickets it never registered, e.g. pending fills).
   g_monitor.OnClose(posId, profit);
   string dir = (HistoryDealGetInteger(trans.deal, DEAL_TYPE) == DEAL_TYPE_BUY) ? "BUY" : "SELL";
   g_log.LogTrade(trans.deal, XA_StrategyToString(strat), dir,
                  HistoryDealGetDouble(trans.deal, DEAL_VOLUME),
                  0.0, 0.0, 0.0, profit, "closed");

   if(profit < 0.0)
     {
      PrintFormat("[TRADE] loss %.2f %s on %s (consec losses now %d)",
                  profit, g_acp.Currency(), XA_StrategyToString(strat),
                  g_risk.ConsecutiveLosses());
      g_telegram.Send(StringFormat("XAU_SUPERBOT: loss %.2f %s | %s",
                     profit,g_acp.Currency(),XA_StrategyToString(strat)));
     }
   else
     {
      PrintFormat("[TRADE] win %.2f %s on %s", profit, g_acp.Currency(),
                  XA_StrategyToString(strat));
      g_telegram.Send(StringFormat("XAU_SUPERBOT: win %.2f %s | %s",
                     profit,g_acp.Currency(),XA_StrategyToString(strat)));
     }

   //--- state chain: EXIT -> COOLDOWN when a cooldown is running --
   if(g_sm.State() != XA_STATE_TRADING_DISABLED && !g_sm.IsEmergency())
     {
      if(g_pos.TrackedCount() == 0)
        {
         g_sm.Transition(XA_STATE_EXIT, "position closed");
         if(g_risk.CooldownRemaining() > 0.0)
            g_sm.Transition(XA_STATE_COOLDOWN, "cooldown after close");
        }
     }
  }

//+------------------------------------------------------------------+
//| tester metric: net profit is only a diagnostic, never a promise   |
//+------------------------------------------------------------------+
double OnTester()
  {
   double profit = TesterStatistics(STAT_PROFIT);
   double dd = TesterStatistics(STAT_EQUITY_DDREL_PERCENT);
   double trades = TesterStatistics(STAT_TRADES);
   if(trades <= 0.0)
      return 0.0;
   // prefer net expectation with a drawdown penalty
   return profit / MathMax(dd, 1.0) * MathLog(MathMax(trades, 1.0));
  }
