//+------------------------------------------------------------------+
//|                                                      Config.mqh  |
//|  All user inputs and their validated mirror. Every number is a   |
//|  STARTING VALUE to be tested - never an optimum.                 |
//+------------------------------------------------------------------+
#ifndef XAUA_CONFIG_MQH
#define XAUA_CONFIG_MQH

#include "Defs.mqh"

enum ENUM_XA_TIER
  {
   XA_TIER_MICRO = 0,   // Micro
   XA_TIER_SMALL = 1,   // Small
   XA_TIER_STANDARD = 2 // Standard / Large
  };

input group "=== 1. IDENTIFICATION ==="
input bool     InpEnabled            = true;            // Bot enabled
input long     InpMagicBase          = 20261109;        // Magic base (strategy id encoded)
input string   InpSymbolOverride     = "";              // Symbol override ("" = use the chart symbol)
input bool     InpAllowRealMoney     = false;           // Allow real-money accounts (explicit)

input group "=== 2. RISK - HARD LIMITS ==="
input double   InpRiskPercentPerTrade= 0.25;           // Risk per trade (% equity)
input double   InpRiskHardCapPct     = 0.25;           // Hard ceiling for risk/trade (% equity)
input double   InpMaxMarginFrac      = 0.25;           // Max margin as fraction of free margin
input double   InpMinLotTolerance    = 1.00;            // Min-lot risk tolerance (1.0 = strict)
input int      InpMaxPositions       = 1;               // Max concurrent positions
input bool     InpAllowSecondPos     = false;           // Allow a second concurrent position
input int      InpMaxConsecutiveLoss = 2;               // Max consecutive losses
input double   InpDailyWarnPct       = 1.0;             // Daily loss warning (%)
input double   InpDailyEmergencyPct  = 2.0;             // Daily loss emergency stop (%)
input double   InpMaxDrawdownPct     = 10.0;            // Max equity drawdown (%)
input double   InpWeeklyLossPct      = 4.0;             // Weekly loss budget (%)
input double   InpMonthlyLossPct     = 8.0;             // Monthly loss budget (%)
input int      InpMaxTradesPerDay    = 4;               // Max trades per day (binding quality filter, see D-033)
input int      InpMaxTradesPerSess   = 3;               // Max trades per session
input int      InpCooldownLossSec    = 1800;            // Cooldown after a loss (sec)
input int      InpCooldownStopSec    = 1800;            // Cooldown after a stop-out (sec)
input bool     InpFlatBeforeWeekend  = true;            // Close before weekend
input int      InpWeekendCloseMinutes= 60;              // Minutes before Friday close to flatten
input int      InpRolloverBlockMin   = 30;              // No entries N min around rollover

input group "=== 3. ACCOUNT TIERS (calibrate per broker) ==="
input double   InpMicroTierEquity    = 100.0;           // Below this = Micro tier
input double   InpStandardTierEquity = 2000.0;          // Above this = Standard tier
input double   InpMicroMinScore      = 88.0;            // Micro tier min score
input int      InpMicroMaxTradesDay  = 2;               // Micro tier max trades/day

input group "=== 4. SETUP GATES ==="
input double   InpMinScore           = 75.0;            // Min composite score (0-100)
input double   InpMinRR              = 1.8;             // Min reward/risk at TP1
input double   InpMaxCostR           = 0.15;            // Max round-trip cost / stop distance
input double   InpMaxSpreadPoints    = 0.0;             // Max spread points (0 = auto percentile)
input double   InpMaxSpreadAtrRatio  = 0.35;            // Max spread / M1 ATR
input int      InpMaxTickAgeSec      = 30;              // Max tick age (sec)
input double   InpMinStopAtrMult     = 0.8;             // Min stop distance in M1 ATR
input double   InpMaxStopAtrMult     = 4.0;             // Max stop distance in M1 ATR
input double   InpSlippagePointsEst  = 5.0;             // Slippage estimate for cost_R
input bool     InpUseLimitAtRetest   = true;            // Limit entry at retest (A/B parameter)
input int      InpLimitExpirySec     = 120;             // Pending entry expiry (sec)
input int      InpPendingMaxAgeBars  = 6;               // Cancel pending entry after N M5 bars
input int      InpMaxPendingOrders   = 2;               // Max concurrent pending entries
input double   InpS2MaxRetestAtr  = 0.45;             // S2: max retest distance (ATR) that can still fill
input int      InpSweepLookbackBars  = 8;               // Max bars since sweep (room for MSS)
input double   InpCostStressFactor   = 1.0;             // G3: multiply modelled costs (1.0 = off)

input group "=== 4b. SCORE CONSIDERATION (score > floor is assessed, not rejected) ==="
input double   InpConsiderScoreFloor = 60.0;            // Scores above this are considered for trading
input double   InpConsiderMinHealth  = 70.0;            // Required market health for a considered setup
input double   InpConsiderMinRRMult  = 1.25;            // RR must exceed InpMinRR by this factor
input double   InpConsiderMaxCostRFrac=0.70;            // costR must stay under this fraction of InpMaxCostR
input double   InpConsiderMinFlow    = 65.0;            // Required order-flow alignment (0 = skip)
input double   InpConsiderMinProb    = 0.60;            // Required model probability (0 = skip)
input bool     InpConsiderRequireMtf = true;            // Higher timeframes must not oppose
input double   InpConsiderRiskScale  = 0.50;            // Size multiplier for a considered setup

input group "=== 4c. ADAPTIVE RISK (AI-chosen size inside the hard envelope) ==="
input bool     InpAdaptiveRisk       = true;            // Let the governor choose the size per trade
input double   InpRiskFloorPct       = 0.05;            // Minimum size it may choose (% equity)
input double   InpAdaptiveVolTarget  = 1.00;            // Volatility targeting strength (0=off, 1=full)
input double   InpAdaptiveCellWeight = 0.50;            // Weight of the learned strategy x regime edge

input group "=== 5. EXECUTION ==="
input int      InpSlippagePoints     = 30;              // Max deviation (points)
input bool     InpCommissionKnown    = false;           // Commission supplied manually
input double   InpCommissionPerLot   = 0.0;             // Round-turn commission per lot (acct ccy)

input group "=== 6. STRATEGIES (live set, rest shadow) ==="
input ENUM_XA_STRATEGY InpLiveStrategy = XA_STRAT_S2_BREAK_RETEST; // Primary live strategy
input bool     InpLiveS1             = true;            // S1 Sweep Reversal also LIVE
input bool     InpLiveS2             = true;            // S2 Breakout+Retest also LIVE
input bool     InpLiveS3             = true;            // S3 Trend Pullback also LIVE
input bool     InpLiveS4             = true;            // S4 Range Reversion also LIVE
input bool     InpLiveS5             = true;            // S5 Opening Range also LIVE
input bool     InpLiveS6             = true;            // S6 Round Number also LIVE
input bool     InpShadowAll          = true;            // Evaluate non-live strategies as shadow
input bool     InpEnableS1           = true;            // Enable S1 Sweep Reversal
input bool     InpEnableS2           = true;            // Enable S2 Breakout+Retest
input bool     InpEnableS3           = true;            // Enable S3 Trend Pullback
input bool     InpEnableS4           = true;            // Enable S4 Range Reversion
input bool     InpEnableS5           = true;            // Enable S5 Opening Range
input bool     InpEnableS6           = true;            // Enable S6 Round Number
input bool     InpEnableS7           = false;           // Enable S7 Post-News (deferred)
input bool     InpLiveS8             = true;            // S8 3/10 Oscillator also LIVE
input bool     InpLiveS9             = true;            // S9 Band Reversion also LIVE
input bool     InpLiveS10            = true;            // S10 Micro Pullback also LIVE
input bool     InpEnableS8           = true;            // Enable S8 3/10 Oscillator Pullback
input bool     InpEnableS9           = true;            // Enable S9 Band Reversion

input group "=== 7. TRAILING SL / TP EXTENSION (A/B) ==="
input bool     InpTrailEnabled       = true;            // Trailing stop enabled
input ENUM_XA_TRAIL InpTrailMode     = XA_TRAIL_COMBINED;// Trail mode
input double   InpTrailAtrBuffer     = 0.6;             // Structure/ATR buffer (x M1 ATR)
input double   InpTrailMinSpreadMult = 3.0;             // Min trail distance (x spread)
input double   InpTrailMinAtrMult    = 0.5;             // Min trail distance (x M1 ATR)
input double   InpTrailStepPoints    = 20.0;            // Min SL step (points)
input int      InpTrailIntervalSec   = 20;              // Min seconds between modifications
input double   InpBreakevenR         = 0.8;             // Break-even trigger (R)
input double   InpStepR              = 0.5;             // Step-by-R increment
input int      InpTimeDecayStartMin  = 20;              // Time-decay tightening start (min)
input bool     InpTpExtensionEnabled = true;            // Trailing take-profit
input double   InpTp1ApproachAtr     = 0.30;            // Approach distance to TP1 (x ATR)
input double   InpTpMaxR             = 4.0;             // Max TP extension (R)
input int      InpTpMaxHoldMin       = 90;              // Max hold for extension (min)
input bool     InpPartialAtTp1       = false;           // Partial close at TP1 (A/B)
input double   InpPartialPct         = 50.0;            // Partial close volume (%)
input bool     InpTimeStopEnabled    = true;            // Time stop enabled
input int      InpTimeStopMin        = 60;              // Time stop (minutes)

input group "=== 8. SESSIONS (UTC) ==="
input bool     InpTradeAsia          = false;           // Trade Asia session
input bool     InpTradeLondon        = true;            // Trade London session
input bool     InpTradeOverlap       = true;            // Trade London/NY overlap
input bool     InpTradeNY            = true;            // Trade New York session
input bool     InpTradeLateUS        = false;           // Trade late US session
input int      InpAsiaStartHour      = 0;               // Asia start (UTC hour)
input int      InpLondonStartHour    = 7;               // London start (UTC hour)
input int      InpOverlapStartHour   = 12;              // Overlap start (UTC hour)
input int      InpOverlapEndHour     = 16;              // Overlap end (UTC hour)
input int      InpNyEndHour          = 21;              // NY end (UTC hour)

input group "=== 9. NEWS ==="
input bool     InpBlockNews          = true;            // Blackout around high-impact news
input int      InpNewsBeforeMin      = 30;              // Blackout minutes before
input int      InpNewsAfterMin       = 15;              // Blackout minutes after
input int      InpNewsMinImportance  = 3;               // Min importance (1 low,2 mod,3 high)
input bool     InpNewsFailClosed     = true;            // Live: no calendar = no trade
input bool     InpTesterStrictCalendar = false;         // Tester: missing calendar = no trade
input string   InpOfflineCalendar    = "XAUA_calendar.csv"; // Tester calendar file (MQL5\Files)

input group "=== 10. AI META-MODEL ==="
input bool     InpAiEnabled          = false;           // ONNX meta-filter enabled
input string   InpAiModelFile        = "xau_meta.onnx"; // Model file
input bool     InpAiModelInCommon    = false;           // Load from Common\Files
input double   InpAiMinProbability   = 0.55;            // Min P(target before stop)
input double   InpAiMicroMinProb     = 0.65;            // Micro tier min probability

input group "=== 12. ACCURACY MODULES (v2.10) ==="
input bool     InpUseMicrostructure  = true;            // Tick microstructure filter (order flow / liquidity)
input int      InpMicroWindowSec     = 30;              // Tick lookback window (sec)
input bool     InpMicroToxicVeto     = true;            // Veto toxic flow / liquidity shock
input double   InpMicroMinFlowScore  = 25.0;            // Min order-flow alignment for the trade side
input bool     InpUseMtf             = true;            // Higher-timeframe confluence (M15 + H1)
input bool     InpMtfVeto            = true;            // Veto when both higher TFs oppose the trade
input bool     InpUseOnlineModel     = true;            // Online logistic meta-filter (own trades only)
input int      InpOnlineMinSamples   = 30;         // Labelled trades before the online model fits
input bool     InpOnlineWarmStart    = true;            // Live: warm-start the online model from prior rows
input bool     InpTesterWarmStart    = false;           // Tester: warm-start too (off = reproducible run)
input double   InpOnlineMinProb      = 0.45;            // Veto below this online P(win)
input double   InpDriftThreshold     = 0.6;             // Feature drift -> shadow only (tighten only)
input bool     InpStrategyDemotion   = true;            // Demote losing strategies to shadow
input int      InpDemotionMinTrades  = 8;               // Closed trades before demotion can trigger
input int      InpAcpReverifyMin     = 15;              // Broker/symbol spec re-verification (min)
input int      InpDisconnectWarnSec  = 60;              // Feed outage warning threshold (sec)

input group "=== 11. TELEMETRY ==="
input bool     InpLogCandidates      = true;            // Log every candidate (taken/rejected)
input bool     InpLogTrades          = true;            // Log closed trades
input string   InpLogPrefix          = "XAUA_";         // Log file prefix (MQL5\Files)
input bool     InpTelegramEnabled    = false;           // Telegram alerts only (no command authority)
input string   InpTelegramBotToken   = "";              // Telegram bot token - enter in MT5 Inputs, never in source
input string   InpTelegramChatId     = "";              // Telegram chat ID - enter in MT5 Inputs
input string   InpTelegramBaseUrl    = "https://api.telegram.org"; // Telegram API base URL
input bool     InpVerbose            = false;           // Verbose journal output
input bool     InpDrawPanel          = true;            // Chart status panel

input group "=== 13. CHART VISUALS ==="
input bool     InpDrawVisuals        = true;            // Draw the structure layer on the chart
input bool     InpDrawTrendLines     = true;            // Swing trend lines
input bool     InpDrawZones          = true;            // Support / resistance zones
input bool     InpDrawLevels         = true;            // Liquidity levels (PDH/PDL/session/round)
input bool     InpDrawSetupProjection= true;            // Entry / stop / target projection
input bool     InpDrawStructureMarks = true;            // BOS / MSS / sweep markers
input bool     InpAddIndicators      = true;            // Add EMA/ATR/RSI indicators to the chart
input int      InpVisualLevels       = 6;               // Max zones drawn per side
input int      InpVisualSwingBars    = 200;             // Bars scanned for swings
input int      InpEmaFastPeriod      = 21;              // Fast EMA period
input int      InpEmaSlowPeriod      = 55;              // Slow EMA period
input int      InpAtrPeriod          = 14;              // ATR period (subwindow)
input int      InpRsiPeriod          = 14;              // RSI period (subwindow)
input color    InpVisBullColor       = clrDodgerBlue;   // Bullish colour
input color    InpVisBearColor       = clrTomato;       // Bearish colour
input color    InpVisZoneColor       = clrSlateGray;    // Zone colour
input color    InpVisSetupColor      = clrGold;         // Setup projection colour

input group "=== 14. FRICTION GUARD (MQL5 article 24236) ==="
input bool     InpUseFrictionGuard   = true;            // Pre-trade friction gate (adaptive spread + velocity)
input double   InpFrictionWindowSec  = 300.0;           // Velocity window (sec)
input double   InpFrictionHorizonSec = 900.0;           // Expected holding time used to project the move (sec)
input double   InpFrictionZLimit     = 3.0;             // Spread Z-score that counts as an anomaly
input double   InpFrictionHardMaxPts = 150.0;           // Absolute spread ceiling (points)
input double   InpFrictionMaxRatio   = 0.65;            // Max friction ratio (cost / projected move)
input double   InpFrictionMinVel     = 0.08;            // Min kinetic velocity (points/sec)
input double   InpFrictionSlippagePts= 20.0;            // Slippage allowance (points)
input double   InpFrictionCommPts    = 0.0;             // Commission allowance (points)
input int      InpFrictionWarmupTicks= 15;              // Calibration ticks before the guard votes
input int      InpFrictionFallbackBars = 3;             // Bars used for velocity when ticks are sparse
input double   InpFrictionPenaltyPts = 8.0;             // Score trim in the MODERATE regime

input group "=== 15. GARMAN-KLASS VOLATILITY (MQL5 article 24839) ==="
input bool     InpUseGarmanKlass     = true;            // Range-based volatility context (squeeze/expansion)
input int      InpGkPeriod           = 20;              // GK window (bars)
input int      InpGkReferencePeriod  = 200;             // GK slow reference EMA (bars)
input double   InpGkSqueezeRatio     = 0.70;            // Sigma/reference below this = squeeze
input double   InpGkExpansionRatio   = 1.40;            // Sigma/reference above this = expansion
input double   InpGkPenaltyPoints    = 6.0;             // Score trim for the wrong regime pairing

input group "=== 16. STRATEGIES S8/S9 + SUITABILITY SCORING (v2.54) ==="
input int      InpS8EmaPeriod        = 20;              // S8 trend filter EMA
input double   InpS8MaxStretchAtr    = 2.5;             // S8 max distance from the EMA (x ATR)
input double   InpS8MinAmplitudeAtr  = 0.03;            // S8 min oscillator cross amplitude (x ATR)
input double   InpS8StopBufferAtr    = 0.35;            // S8 stop buffer beyond the swing (x ATR)
input int      InpS9Period           = 20;              // S9 rolling mean/stdev window
input double   InpS9BandSigma        = 2.0;             // S9 stretch in standard deviations
input double   InpS9MinDistanceAtr   = 0.80;            // S9 min distance from the mean (x ATR)
input double   InpS9StopBufferAtr    = 0.35;            // S9 stop buffer beyond the extreme (x ATR)
input bool     InpS9AllowNonRange    = false;           // S9 may fade outside the RANGE regime
input bool     InpS10Enabled         = true;            // Enable S10 Micro Pullback Continuation
input int      InpS10FastEma         = 8;               // S10 fast EMA (closed M5 bars)
input int      InpS10SlowEma         = 21;              // S10 slow trend EMA
input double   InpS10MaxExtAtr       = 0.60;            // S10 max distance from fast EMA (x ATR)
input double   InpS10MaxPullAtr      = 1.20;            // S10 max pullback depth (x ATR)
input double   InpS10StopBufferAtr   = 0.30;            // S10 stop buffer beyond the 2-bar extreme (x ATR)
input bool     InpSuitabilityScored  = true;            // Scored admission for 60+ setups (else 9 hard ANDs)
input double   InpConsiderMinSuit    = 55.0;            // Min suitability score to admit a considered setup
input bool     InpConsiderBypassHardGates = false;      // Considered setups skip the RR/costR hard gates
input double   InpMinHealthScan      = 55.0;            // Min market health for the scan stage
input double   InpMinHealthGate      = 50.0;            // Min market health for the entry gate

//+------------------------------------------------------------------+
//| Validated configuration mirror                                   |
//+------------------------------------------------------------------+
class CXAConfig
  {
public:
   // identification
   bool              enabled;
   long              magicBase;
   string            symbolOverride;
   bool              allowRealMoney;
   // risk
   double            riskPercent;
   double            riskHardCapPct;
   double            maxMarginFrac;
   double            minLotTolerance;
   int               maxPositions;
   bool              allowSecondPos;
   int               maxConsecutiveLoss;
  double            dailyWarnPct;
  double            dailyEmergencyPct;
  double            maxDrawdownPct;
   double            weeklyLossPct;
   double            monthlyLossPct;
   int               maxTradesPerDay;
   int               maxTradesPerSession;
   int               cooldownLossSec;
   int               cooldownStopSec;
   bool              flatBeforeWeekend;
   int               weekendCloseMinutes;
   int               rolloverBlockMin;
   // tiers
   double            microTierEquity;
   double            standardTierEquity;
   double            microMinScore;
   int               microMaxTradesDay;
   // gates
   double            minScore;
   double            minRR;
   double            maxCostR;
   double            maxSpreadPoints;
   double            maxSpreadAtrRatio;
   int               maxTickAgeSec;
   double            minStopAtrMult;
   double            maxStopAtrMult;
   double            slippagePointsEst;
   double            costStressFactor;
   bool              useLimitAtRetest;
   int               limitExpirySec;
   int               pendingMaxAgeBars;
   int               maxPendingOrders;
   double            s2MaxRetestAtr;
   int               sweepLookbackBars;
   //--- score consideration: a score above the floor is ASSESSED against
   //--- market conditions instead of being rejected outright.
   double            considerScoreFloor;
   double            considerMinHealth;
   double            considerMinRRMult;
   double            considerMaxCostRFrac;
   double            considerMinFlow;
   double            considerMinProbability;
   bool              considerRequireMtf;
   double            considerRiskScale;
   //--- adaptive risk: the governor picks the size inside the envelope
   bool              adaptiveRisk;
   double            riskFloorPct;
   double            adaptiveVolTarget;
   double            adaptiveCellWeight;
   //--- friction guard (v2.54, article 24236)
   bool              useFrictionGuard;
   double            frictionWindowSec;
   double            frictionHorizonSec;
   double            frictionZLimit;
   double            frictionHardSpreadMax;
   double            frictionMaxRatio;
   double            frictionMinVelocity;
   double            frictionSlippagePts;
   double            frictionCommissionPts;
   int               frictionWarmupTicks;
   int               frictionFallbackBars;
   double            frictionPenaltyPoints;
   //--- Garman-Klass volatility (v2.54, article 24839)
   bool              useGarmanKlass;
   int               gkPeriod;
   int               gkReferencePeriod;
   double            gkSqueezeRatio;
   double            gkExpansionRatio;
   double            gkPenaltyPoints;
   //--- S8 oscillator pullback / S9 band reversion (v2.54)
   bool              enableS8;
   bool              enableS9;
   int               s8EmaPeriod;
   double            s8MaxStretchAtr;
   double            s8MinAmplitudeAtr;
   double            s8StopBufferAtr;
   int               s9Period;
   double            s9BandSigma;
   double            s9MinDistanceAtr;
   double            s9StopBufferAtr;
   bool              s9AllowNonRange;
   bool              enableS10;
   int               s10FastEma;
   int               s10SlowEma;
   double            s10MaxExtAtr;
   double            s10MaxPullAtr;
   double            s10StopBufferAtr;
   //--- scored admission for the 60+ consideration path (v2.54)
   bool              suitabilityScored;
   double            considerMinSuitability;
   double            minHealthScan;
   double            minHealthGate;
   bool              considerBypassHardGates;
   // execution
   int               slippagePoints;
   bool              commissionKnown;
   double            commissionPerLot;
   // strategies
   ENUM_XA_STRATEGY  liveStrategy;         // primary live strategy (label)
   uint              liveMask;              // bit per strategy allowed LIVE
   bool              shadowAll;
   bool              enableS1;
   bool              enableS2;
   bool              enableS3;
   bool              enableS4;
   bool              enableS5;
   bool              enableS6;
   bool              enableS7;
   // trailing
   bool              trailEnabled;
   ENUM_XA_TRAIL     trailMode;
   double            trailAtrBuffer;
   double            trailMinSpreadMult;
   double            trailMinAtrMult;
   double            trailStepPoints;
   int               trailIntervalSec;
   double            breakevenR;
   double            stepR;
   int               timeDecayStartMin;
   bool              tpExtensionEnabled;
   double            tp1ApproachAtr;
   double            tpMaxR;
   int               tpMaxHoldMin;
   bool              partialAtTp1;
   double            partialPct;
   bool              timeStopEnabled;
   int               timeStopMin;
   // sessions
   bool              tradeAsia;
   bool              tradeLondon;
   bool              tradeOverlap;
   bool              tradeNY;
   bool              tradeLateUS;
   int               asiaStartHour;
   int               londonStartHour;
   int               overlapStartHour;
   int               overlapEndHour;
   int               nyEndHour;
   // news
   bool              blockNews;
   int               newsBeforeMin;
   int               newsAfterMin;
   int               newsMinImportance;
   bool              newsFailClosed;
   bool              testerStrictCalendar;
   string            offlineCalendar;
   // AI
   bool              aiEnabled;
   string            aiModelFile;
   bool              aiModelInCommon;
   double            aiMinProbability;
   double            aiMicroMinProbability;
   // accuracy modules
   bool              useMicrostructure;
   int               microWindowSec;
   bool              microToxicVeto;
   double            microMinFlowScore;
   bool              useMtf;
   bool              mtfVeto;
   bool              useOnlineModel;
   int               onlineMinSamples;
   bool              onlineWarmStart;
   bool              testerWarmStart;
   double            onlineMinProbability;
   double            driftThreshold;
   bool              strategyDemotion;
   int               demotionMinTrades;
   int               acpReverifyMin;
   int               disconnectWarnSec;
   // telemetry
   bool              logCandidates;
   bool              logTrades;
   string            logPrefix;
   bool              telegramEnabled;
   string            telegramBotToken;
   string            telegramChatId;
   string            telegramBaseUrl;
   bool              verbose;
   bool              drawPanel;
   // chart visuals
   bool              drawVisuals;
   bool              drawTrendLines;
   bool              drawZones;
   bool              drawLevels;
   bool              drawSetupProjection;
   bool              drawStructureMarks;
   bool              addIndicators;
   int               visualLevels;
   int               visualSwingBars;
   int               emaFastPeriod;
   int               emaSlowPeriod;
   int               atrPeriod;
   int               rsiPeriod;
   color             visBullColor;
   color             visBearColor;
   color             visZoneColor;
   color             visSetupColor;

                     CXAConfig() { Load(); }

   void              Load()
     {
      enabled            = InpEnabled;
      magicBase          = InpMagicBase;
      symbolOverride     = InpSymbolOverride;
      allowRealMoney     = InpAllowRealMoney;

      riskPercent        = InpRiskPercentPerTrade;
      riskHardCapPct     = InpRiskHardCapPct;
      maxMarginFrac      = InpMaxMarginFrac;
      minLotTolerance    = InpMinLotTolerance;
      maxPositions       = InpMaxPositions;
      allowSecondPos     = InpAllowSecondPos;
      maxConsecutiveLoss = InpMaxConsecutiveLoss;
      dailyWarnPct       = InpDailyWarnPct;
      dailyEmergencyPct  = InpDailyEmergencyPct;
      maxDrawdownPct     = InpMaxDrawdownPct;
      weeklyLossPct      = InpWeeklyLossPct;
      monthlyLossPct     = InpMonthlyLossPct;
      maxTradesPerDay    = InpMaxTradesPerDay;
      maxTradesPerSession= InpMaxTradesPerSess;
      cooldownLossSec    = InpCooldownLossSec;
      cooldownStopSec    = InpCooldownStopSec;
      flatBeforeWeekend  = InpFlatBeforeWeekend;
      weekendCloseMinutes= InpWeekendCloseMinutes;
      rolloverBlockMin   = InpRolloverBlockMin;

      microTierEquity    = InpMicroTierEquity;
      standardTierEquity = InpStandardTierEquity;
      microMinScore      = InpMicroMinScore;
      microMaxTradesDay  = InpMicroMaxTradesDay;

      minScore           = InpMinScore;
      minRR              = InpMinRR;
      maxCostR           = InpMaxCostR;
      maxSpreadPoints    = InpMaxSpreadPoints;
      maxSpreadAtrRatio  = InpMaxSpreadAtrRatio;
      maxTickAgeSec      = InpMaxTickAgeSec;
      minStopAtrMult     = InpMinStopAtrMult;
      maxStopAtrMult     = InpMaxStopAtrMult;
      slippagePointsEst  = InpSlippagePointsEst;
      costStressFactor   = InpCostStressFactor;
      useLimitAtRetest   = InpUseLimitAtRetest;
      limitExpirySec     = InpLimitExpirySec;
      pendingMaxAgeBars  = InpPendingMaxAgeBars;
   maxPendingOrders   = InpMaxPendingOrders;
      s2MaxRetestAtr     = InpS2MaxRetestAtr;
      sweepLookbackBars  = InpSweepLookbackBars;

      considerScoreFloor = InpConsiderScoreFloor;
      considerMinHealth  = InpConsiderMinHealth;
      considerMinRRMult  = InpConsiderMinRRMult;
      considerMaxCostRFrac = InpConsiderMaxCostRFrac;
      considerMinFlow    = InpConsiderMinFlow;
      considerMinProbability = InpConsiderMinProb;
      considerRequireMtf = InpConsiderRequireMtf;
      considerRiskScale  = InpConsiderRiskScale;

      adaptiveRisk       = InpAdaptiveRisk;
      riskFloorPct       = InpRiskFloorPct;
      adaptiveVolTarget  = InpAdaptiveVolTarget;
      adaptiveCellWeight = InpAdaptiveCellWeight;

      useFrictionGuard      = InpUseFrictionGuard;
      frictionWindowSec     = InpFrictionWindowSec;
      frictionHorizonSec    = InpFrictionHorizonSec;
      frictionZLimit        = InpFrictionZLimit;
      frictionHardSpreadMax = InpFrictionHardMaxPts;
      frictionMaxRatio      = InpFrictionMaxRatio;
      frictionMinVelocity   = InpFrictionMinVel;
      frictionSlippagePts   = InpFrictionSlippagePts;
      frictionCommissionPts = InpFrictionCommPts;
      frictionWarmupTicks   = InpFrictionWarmupTicks;
      frictionFallbackBars  = InpFrictionFallbackBars;
      frictionPenaltyPoints = InpFrictionPenaltyPts;

      useGarmanKlass    = InpUseGarmanKlass;
      gkPeriod          = InpGkPeriod;
      gkReferencePeriod = InpGkReferencePeriod;
      gkSqueezeRatio    = InpGkSqueezeRatio;
      gkExpansionRatio  = InpGkExpansionRatio;
      gkPenaltyPoints   = InpGkPenaltyPoints;

      enableS8          = InpEnableS8;
      enableS9          = InpEnableS9;
      enableS10          = InpS10Enabled;
      s10FastEma         = InpS10FastEma;
      s10SlowEma         = InpS10SlowEma;
      s10MaxExtAtr       = InpS10MaxExtAtr;
      s10MaxPullAtr      = InpS10MaxPullAtr;
      s10StopBufferAtr   = InpS10StopBufferAtr;
      s8EmaPeriod       = InpS8EmaPeriod;
      s8MaxStretchAtr   = InpS8MaxStretchAtr;
      s8MinAmplitudeAtr = InpS8MinAmplitudeAtr;
      s8StopBufferAtr   = InpS8StopBufferAtr;
      s9Period          = InpS9Period;
      s9BandSigma       = InpS9BandSigma;
      s9MinDistanceAtr  = InpS9MinDistanceAtr;
      s9StopBufferAtr   = InpS9StopBufferAtr;
      s9AllowNonRange   = InpS9AllowNonRange;
      suitabilityScored = InpSuitabilityScored;
      considerMinSuitability = InpConsiderMinSuit;
      minHealthScan          = InpMinHealthScan;
      minHealthGate          = InpMinHealthGate;
      considerBypassHardGates = InpConsiderBypassHardGates;

      slippagePoints     = InpSlippagePoints;
      commissionKnown    = InpCommissionKnown;
      commissionPerLot   = InpCommissionPerLot;

      liveStrategy       = InpLiveStrategy;
      //--- live set: the primary strategy is always live; every other
      //--- strategy can be promoted to LIVE explicitly. Promotion is an
      //--- *operator* decision, never a runtime one: the router may only
      //--- downgrade LIVE -> SHADOW.
      liveMask           = LiveBit(InpLiveStrategy);
      if(InpLiveS1)      liveMask |= LiveBit(XA_STRAT_S1_SWEEP);
      if(InpLiveS2)      liveMask |= LiveBit(XA_STRAT_S2_BREAK_RETEST);
      if(InpLiveS3)      liveMask |= LiveBit(XA_STRAT_S3_TREND_PULLBACK);
      if(InpLiveS4)      liveMask |= LiveBit(XA_STRAT_S4_RANGE_REVERT);
      if(InpLiveS5)      liveMask |= LiveBit(XA_STRAT_S5_OPENING_RANGE);
      if(InpLiveS6)      liveMask |= LiveBit(XA_STRAT_S6_ROUND_NUMBER);
      if(InpLiveS8)      liveMask |= LiveBit(XA_STRAT_S8_OSCILLATOR);
      if(InpLiveS9)      liveMask |= LiveBit(XA_STRAT_S9_BAND_REVERT);
      if(InpLiveS10)     liveMask |= LiveBit(XA_STRAT_S10_MICRO_PULL);
      //--- S7 is deferred (shadow only) until its own gate is signed off
      liveMask          &= ~LiveBit(XA_STRAT_S7_POST_NEWS);
      shadowAll          = InpShadowAll;
      enableS1           = InpEnableS1;
      enableS2           = InpEnableS2;
      enableS3           = InpEnableS3;
      enableS4           = InpEnableS4;
      enableS5           = InpEnableS5;
      enableS6           = InpEnableS6;
      enableS7           = InpEnableS7;
      enableS8           = InpEnableS8;
      enableS9           = InpEnableS9;
      enableS10          = InpS10Enabled;
      s10FastEma         = InpS10FastEma;
      s10SlowEma         = InpS10SlowEma;
      s10MaxExtAtr       = InpS10MaxExtAtr;
      s10MaxPullAtr      = InpS10MaxPullAtr;
      s10StopBufferAtr   = InpS10StopBufferAtr;

      trailEnabled       = InpTrailEnabled;
      trailMode          = InpTrailMode;
      trailAtrBuffer     = InpTrailAtrBuffer;
      trailMinSpreadMult = InpTrailMinSpreadMult;
      trailMinAtrMult    = InpTrailMinAtrMult;
      trailStepPoints    = InpTrailStepPoints;
      trailIntervalSec   = InpTrailIntervalSec;
      breakevenR         = InpBreakevenR;
      stepR              = InpStepR;
      timeDecayStartMin  = InpTimeDecayStartMin;
      tpExtensionEnabled = InpTpExtensionEnabled;
      tp1ApproachAtr     = InpTp1ApproachAtr;
      tpMaxR             = InpTpMaxR;
      tpMaxHoldMin       = InpTpMaxHoldMin;
      partialAtTp1       = InpPartialAtTp1;
      partialPct         = InpPartialPct;
      timeStopEnabled    = InpTimeStopEnabled;
      timeStopMin        = InpTimeStopMin;

      tradeAsia          = InpTradeAsia;
      tradeLondon        = InpTradeLondon;
      tradeOverlap       = InpTradeOverlap;
      tradeNY            = InpTradeNY;
      tradeLateUS        = InpTradeLateUS;
      asiaStartHour      = InpAsiaStartHour;
      londonStartHour    = InpLondonStartHour;
      overlapStartHour   = InpOverlapStartHour;
      overlapEndHour     = InpOverlapEndHour;
      nyEndHour          = InpNyEndHour;

      blockNews          = InpBlockNews;
      newsBeforeMin      = InpNewsBeforeMin;
      newsAfterMin       = InpNewsAfterMin;
      newsMinImportance  = InpNewsMinImportance;
      newsFailClosed     = InpNewsFailClosed;
      testerStrictCalendar = InpTesterStrictCalendar;
      offlineCalendar    = InpOfflineCalendar;

      aiEnabled          = InpAiEnabled;
      aiModelFile        = InpAiModelFile;
      aiModelInCommon    = InpAiModelInCommon;
      aiMinProbability   = InpAiMinProbability;
      aiMicroMinProbability = InpAiMicroMinProb;

      useMicrostructure  = InpUseMicrostructure;
      microWindowSec     = InpMicroWindowSec;
      microToxicVeto     = InpMicroToxicVeto;
      microMinFlowScore  = InpMicroMinFlowScore;
      useMtf             = InpUseMtf;
      mtfVeto            = InpMtfVeto;
      useOnlineModel     = InpUseOnlineModel;
      onlineMinSamples   = InpOnlineMinSamples;
      onlineWarmStart    = InpOnlineWarmStart;
      testerWarmStart    = InpTesterWarmStart;
      onlineMinProbability = InpOnlineMinProb;
      driftThreshold     = InpDriftThreshold;
      strategyDemotion   = InpStrategyDemotion;
      demotionMinTrades  = InpDemotionMinTrades;
      acpReverifyMin     = InpAcpReverifyMin;
      disconnectWarnSec  = InpDisconnectWarnSec;

      logCandidates      = InpLogCandidates;
      logTrades          = InpLogTrades;
      logPrefix          = InpLogPrefix;
      telegramEnabled    = InpTelegramEnabled;
      telegramBotToken   = InpTelegramBotToken;
      telegramChatId     = InpTelegramChatId;
      telegramBaseUrl    = InpTelegramBaseUrl;
      verbose            = InpVerbose;
      drawPanel          = InpDrawPanel;

      drawVisuals        = InpDrawVisuals;
      drawTrendLines     = InpDrawTrendLines;
      drawZones          = InpDrawZones;
      drawLevels         = InpDrawLevels;
      drawSetupProjection= InpDrawSetupProjection;
      drawStructureMarks = InpDrawStructureMarks;
      addIndicators      = InpAddIndicators;
      visualLevels       = InpVisualLevels;
      visualSwingBars    = InpVisualSwingBars;
      emaFastPeriod      = InpEmaFastPeriod;
      emaSlowPeriod      = InpEmaSlowPeriod;
      atrPeriod          = InpAtrPeriod;
      rsiPeriod          = InpRsiPeriod;
      visBullColor       = InpVisBullColor;
      visBearColor       = InpVisBearColor;
      visZoneColor       = InpVisZoneColor;
      visSetupColor      = InpVisSetupColor;
     }

   //--- validate hard bounds; refuse to start on nonsense -----------
   bool              Validate(string &reason)
     {
      reason = "";
      if(!MathIsValidNumber(riskHardCapPct) || riskHardCapPct <= 0.0 || riskHardCapPct > 0.25)
        { reason = "riskHardCapPct must be in (0,0.25] for the Superbot risk profile"; return false; }
      if(!MathIsValidNumber(maxMarginFrac) || maxMarginFrac < 0.10 || maxMarginFrac > 0.95)
        { reason = "maxMarginFrac must be in [0.10,0.95]"; return false; }
      if(!MathIsValidNumber(riskPercent) || riskPercent <= 0.0 || riskPercent > riskHardCapPct)
        { reason = "riskPercent must be in (0, riskHardCapPct]"; return false; }
      if(!MathIsValidNumber(minLotTolerance) || minLotTolerance < 1.0 || minLotTolerance > 3.0)
        { reason = "minLotTolerance must be in [1.0,3.0]"; return false; }
      if(limitExpirySec < 30 || limitExpirySec > 86400)
        { reason = "limitExpirySec must be 30..86400"; return false; }
      if(pendingMaxAgeBars < 1 || pendingMaxAgeBars > 288)
        { reason = "pendingMaxAgeBars must be 1..288"; return false; }
      if(maxPendingOrders < 1 || maxPendingOrders > 8)
        { reason = "maxPendingOrders must be 1..8"; return false; }
      if(s2MaxRetestAtr <= 0.0 || s2MaxRetestAtr > 3.0)
        { reason = "s2MaxRetestAtr must be in (0,3.0]"; return false; }
      if(maxPositions < 1 || maxPositions > 8)
        { reason = "maxPositions must be 1..8"; return false; }
      if(!allowSecondPos && maxPositions > 1)
        { reason = "second position disabled: maxPositions forced to 1"; maxPositions = 1; }
      if(maxConsecutiveLoss < 1)
        { reason = "maxConsecutiveLoss must be >= 1"; return false; }
      if(dailyWarnPct <= 0.0 || dailyEmergencyPct <= dailyWarnPct || dailyEmergencyPct > 100.0)
        { reason = "daily loss budget invalid"; return false; }
      if(maxDrawdownPct <= 0.0 || maxDrawdownPct > 100.0)
        { reason = "maxDrawdownPct invalid"; return false; }
      if(weeklyLossPct <= 0.0 || monthlyLossPct <= 0.0)
        { reason = "weekly/monthly budgets invalid"; return false; }
      if(maxTradesPerDay < 1 || maxTradesPerSession < 1)
        { reason = "trade count limits invalid"; return false; }
      //--- the live set must be executable: at least one live strategy, and
      //--- every live strategy must also be enabled. Otherwise the mask and
      //--- the enable flags disagree and activity silently disappears.
      if(LiveStrategyCount() < 1)
        { reason = "no live strategy: set InpLiveStrategy or an InpLiveSx flag"; return false; }
      for(int li = (int)XA_STRAT_S1_SWEEP; li <= (int)XA_STRAT_S10_MICRO_PULL; li++)
        {
         ENUM_XA_STRATEGY ls = (ENUM_XA_STRATEGY)li;
         if(StrategyLive(ls) && !StrategyEnabled(ls))
           { reason = StringFormat("live strategy %s is disabled (InpEnableS*)", XA_StrategyToString(ls)); return false; }
        }
      if(minRR <= 0.0)
        { reason = "minRR invalid"; return false; }
      if(maxCostR <= 0.0 || maxCostR >= 1.0)
        { reason = "maxCostR must be in (0,1)"; return false; }
      if(costStressFactor < 0.25 || costStressFactor > 10.0)
        { reason = "costStressFactor must be 0.25..10"; return false; }
      if(maxSpreadAtrRatio <= 0.0)
        { reason = "maxSpreadAtrRatio invalid"; return false; }
      if(minStopAtrMult <= 0.0 || maxStopAtrMult <= minStopAtrMult)
        { reason = "stop ATR multipliers invalid"; return false; }
      if(sweepLookbackBars < 4 || sweepLookbackBars > 60)
        { reason = "sweepLookbackBars must be 4..60 (MSS needs room after the sweep)"; return false; }
      if(!MathIsValidNumber(microTierEquity) || microTierEquity < 0.0 ||
         standardTierEquity <= microTierEquity)
        { reason = "tier thresholds invalid"; return false; }
      if(minScore < 0.0 || minScore > 100.0 || microMinScore < 0.0 || microMinScore > 100.0)
        { reason = "score thresholds invalid"; return false; }
      if(aiEnabled && (aiMinProbability <= 0.0 || aiMinProbability >= 1.0))
        { reason = "aiMinProbability invalid"; return false; }
      if(trailEnabled && (trailMinAtrMult <= 0.0 || trailMinSpreadMult <= 0.0))
        { reason = "trail minimums invalid"; return false; }
      if(tpExtensionEnabled && tpMaxR <= minRR)
        { reason = "tpMaxR must exceed minRR"; return false; }
      if(asiaStartHour < 0 || asiaStartHour > 23 || londonStartHour < 0 || londonStartHour > 23 ||
         overlapStartHour < 0 || overlapStartHour > 23 || overlapEndHour < 0 || overlapEndHour > 24 ||
         nyEndHour < 0 || nyEndHour > 24 || overlapEndHour <= overlapStartHour || nyEndHour <= overlapEndHour)
        { reason = "session hour windows invalid (UTC)"; return false; }
      if(newsBeforeMin < 0 || newsAfterMin < 0)
        { reason = "news window invalid"; return false; }
      if(microWindowSec < 5 || microWindowSec > 600)
        { reason = "microWindowSec must be 5..600"; return false; }
      if(microMinFlowScore < 0.0 || microMinFlowScore > 50.0)
        { reason = "microMinFlowScore must be 0..50 (50 = no filter)"; return false; }
      if(onlineMinSamples < 10 || onlineMinSamples > 5000)
        { reason = "onlineMinSamples must be 10..5000"; return false; }
      if(useOnlineModel && (onlineMinProbability <= 0.0 || onlineMinProbability >= 1.0))
        { reason = "onlineMinProbability invalid"; return false; }
      if(driftThreshold <= 0.1 || driftThreshold > 5.0)
        { reason = "driftThreshold must be in (0.1,5]"; return false; }
      if(demotionMinTrades < 5)
        { reason = "demotionMinTrades must be >= 5"; return false; }
      if(acpReverifyMin < 0 || acpReverifyMin > 1440)
        { reason = "acpReverifyMin must be 0..1440"; return false; }
      if(disconnectWarnSec < 10)
        { reason = "disconnectWarnSec must be >= 10"; return false; }
      //--- score consideration: the floor must sit below the entry bar,
      //--- otherwise "considered" would silently mean "always accepted".
      if(considerScoreFloor < 0.0 || considerScoreFloor > 100.0)
        { reason = "considerScoreFloor must be 0..100"; return false; }
      if(considerScoreFloor > minScore)
        { reason = "considerScoreFloor must not exceed minScore"; return false; }
      if(considerMinHealth < 0.0 || considerMinHealth > 100.0)
        { reason = "considerMinHealth must be 0..100"; return false; }
      if(considerMinRRMult < 1.0 || considerMinRRMult > 3.0)
        { reason = "considerMinRRMult must be 1.0..3.0 (tighten only)"; return false; }
      if(considerMaxCostRFrac <= 0.0 || considerMaxCostRFrac > 1.0)
        { reason = "considerMaxCostRFrac must be in (0,1]"; return false; }
      if(considerMinFlow < 0.0 || considerMinFlow > 100.0)
        { reason = "considerMinFlow must be 0..100"; return false; }
      if(considerMinProbability < 0.0 || considerMinProbability >= 1.0)
        { reason = "considerMinProbability must be in [0,1)"; return false; }
      if(considerRiskScale <= 0.0 || considerRiskScale > 1.0)
        { reason = "considerRiskScale must be in (0,1]"; return false; }
      //--- adaptive risk envelope
      if(riskFloorPct < 0.0 || riskFloorPct > riskPercent)
        { reason = "riskFloorPct must be 0..riskPercent"; return false; }
      if(adaptiveVolTarget < 0.0 || adaptiveVolTarget > 2.0)
        { reason = "adaptiveVolTarget must be 0..2"; return false; }
      if(adaptiveCellWeight < 0.0 || adaptiveCellWeight > 1.5)
        { reason = "adaptiveCellWeight must be 0..1.5"; return false; }
      //--- visuals
      if(visualLevels < 1 || visualLevels > 20)
        { reason = "visualLevels must be 1..20"; return false; }
      if(visualSwingBars < 50 || visualSwingBars > 2000)
        { reason = "visualSwingBars must be 50..2000"; return false; }
      if(emaFastPeriod < 2 || emaSlowPeriod <= emaFastPeriod || emaSlowPeriod > 500)
        { reason = "EMA periods invalid (need 2 <= fast < slow <= 500)"; return false; }
      if(atrPeriod < 2 || atrPeriod > 200 || rsiPeriod < 2 || rsiPeriod > 200)
        { reason = "ATR/RSI periods must be 2..200"; return false; }
      //--- friction guard (v2.54)
      if(frictionWindowSec < 1.0 || frictionWindowSec > 86400.0)
        { reason = "frictionWindowSec must be 1..86400"; return false; }
      if(frictionHorizonSec < 1.0 || frictionHorizonSec > 86400.0)
        { reason = "frictionHorizonSec must be 1..86400"; return false; }
      if(frictionZLimit < 1.0 || frictionZLimit > 10.0)
        { reason = "frictionZLimit must be 1..10"; return false; }
      if(frictionHardSpreadMax <= 0.0)
        { reason = "frictionHardSpreadMax must be > 0"; return false; }
      if(frictionMaxRatio <= 0.05 || frictionMaxRatio > 5.0)
        { reason = "frictionMaxRatio must be in (0.05,5]"; return false; }
      if(frictionMinVelocity < 0.0 || frictionMinVelocity > 100.0)
        { reason = "frictionMinVelocity must be 0..100"; return false; }
      if(frictionSlippagePts < 0.0 || frictionSlippagePts > 1000.0)
        { reason = "frictionSlippagePts must be 0..1000"; return false; }
      if(frictionCommissionPts < 0.0 || frictionCommissionPts > 1000.0)
        { reason = "frictionCommissionPts must be 0..1000"; return false; }
      if(frictionWarmupTicks < 0 || frictionWarmupTicks > 500)
        { reason = "frictionWarmupTicks must be 0..500"; return false; }
      if(frictionFallbackBars < 2 || frictionFallbackBars > 50)
        { reason = "frictionFallbackBars must be 2..50"; return false; }
      if(frictionPenaltyPoints < 0.0 || frictionPenaltyPoints > 50.0)
        { reason = "frictionPenaltyPoints must be 0..50"; return false; }
      //--- Garman-Klass (v2.54)
      if(gkPeriod < 5 || gkPeriod > 500)
        { reason = "gkPeriod must be 5..500"; return false; }
      if(gkReferencePeriod < gkPeriod || gkReferencePeriod > 5000)
        { reason = "gkReferencePeriod must be >= gkPeriod and <= 5000"; return false; }
      if(gkSqueezeRatio <= 0.1 || gkSqueezeRatio >= 1.0)
        { reason = "gkSqueezeRatio must be in (0.1,1.0)"; return false; }
      if(gkExpansionRatio <= 1.0 || gkExpansionRatio > 5.0)
        { reason = "gkExpansionRatio must be in (1,5]"; return false; }
      if(gkPenaltyPoints < 0.0 || gkPenaltyPoints > 50.0)
        { reason = "gkPenaltyPoints must be 0..50"; return false; }
      //--- S8 / S9 (v2.54)
      if(s8EmaPeriod < 3 || s8EmaPeriod > 200)
        { reason = "s8EmaPeriod must be 3..200"; return false; }
      if(s8MaxStretchAtr < 0.5 || s8MaxStretchAtr > 10.0)
        { reason = "s8MaxStretchAtr must be 0.5..10"; return false; }
      if(s8MinAmplitudeAtr < 0.0 || s8MinAmplitudeAtr > 1.0)
        { reason = "s8MinAmplitudeAtr must be 0..1"; return false; }
      if(s8StopBufferAtr < 0.0 || s8StopBufferAtr > 2.0)
        { reason = "s8StopBufferAtr must be 0..2"; return false; }
      if(s9Period < 5 || s9Period > 200)
        { reason = "s9Period must be 5..200"; return false; }
      if(s9BandSigma < 1.0 || s9BandSigma > 4.0)
        { reason = "s9BandSigma must be 1..4"; return false; }
      if(s10FastEma < 2 || s10FastEma > 100)
        { reason = "s10FastEma must be 2..100"; return false; }
      if(s10SlowEma <= s10FastEma || s10SlowEma > 400)
        { reason = "s10SlowEma must be above s10FastEma and <= 400"; return false; }
      if(s10MaxExtAtr < 0.1 || s10MaxExtAtr > 5.0)
        { reason = "s10MaxExtAtr must be 0.1..5"; return false; }
      if(s10MaxPullAtr < 0.2 || s10MaxPullAtr > 5.0)
        { reason = "s10MaxPullAtr must be 0.2..5"; return false; }
      if(s10StopBufferAtr < 0.0 || s10StopBufferAtr > 3.0)
        { reason = "s10StopBufferAtr must be 0..3"; return false; }
      if(s9MinDistanceAtr < 0.0 || s9MinDistanceAtr > 5.0)
        { reason = "s9MinDistanceAtr must be 0..5"; return false; }
      if(s9StopBufferAtr < 0.0 || s9StopBufferAtr > 2.0)
        { reason = "s9StopBufferAtr must be 0..2"; return false; }
      if(considerMinSuitability < 0.0 || considerMinSuitability > 100.0)
        { reason = "considerMinSuitability must be 0..100"; return false; }
      if(minHealthScan < 0.0 || minHealthScan > 100.0)
        { reason = "minHealthScan must be 0..100"; return false; }
      if(minHealthGate < 0.0 || minHealthGate > 100.0)
        { reason = "minHealthGate must be 0..100"; return false; }
      return true;
     }

   //--- effective thresholds per account tier ----------------------
   double            EffectiveMinScore(const ENUM_XA_TIER tier) const
     {
      if(tier == XA_TIER_MICRO)
         return MathMax(minScore, microMinScore);
      return minScore;
     }

   double            EffectiveMinProbability(const ENUM_XA_TIER tier) const
     {
      if(tier == XA_TIER_MICRO)
         return MathMax(aiMinProbability, aiMicroMinProbability);
      return aiMinProbability;
     }

   int               EffectiveMaxTradesPerDay(const ENUM_XA_TIER tier) const
     {
      if(tier == XA_TIER_MICRO)
         return MathMin(maxTradesPerDay, microMaxTradesDay);
      return maxTradesPerDay;
     }

   //--- strategy enable flag ---------------------------------------
   bool              StrategyEnabled(const ENUM_XA_STRATEGY s) const
     {
      switch(s)
        {
         case XA_STRAT_S1_SWEEP:          return enableS1;
         case XA_STRAT_S2_BREAK_RETEST:   return enableS2;
         case XA_STRAT_S3_TREND_PULLBACK: return enableS3;
         case XA_STRAT_S4_RANGE_REVERT:   return enableS4;
         case XA_STRAT_S5_OPENING_RANGE:  return enableS5;
         case XA_STRAT_S6_ROUND_NUMBER:   return enableS6;
         case XA_STRAT_S7_POST_NEWS:      return enableS7;
         case XA_STRAT_S8_OSCILLATOR:     return enableS8;
         case XA_STRAT_S9_BAND_REVERT:    return enableS9;
         case XA_STRAT_S10_MICRO_PULL:    return enableS10;
         default:                         return false;
        }
     }

   //--- live set ---------------------------------------------------
   static uint       LiveBit(const ENUM_XA_STRATEGY s)
     {
      if(s <= XA_STRAT_NONE || s > XA_STRAT_S10_MICRO_PULL)
         return 0u;
      return (1u << (uint)s);
     }

   bool              StrategyLive(const ENUM_XA_STRATEGY s) const
     {
      uint bit = LiveBit(s);
      return (bit != 0u && (liveMask & bit) != 0u);
     }

   int               LiveStrategyCount() const
     {
      int n = 0;
      for(int i = (int)XA_STRAT_S1_SWEEP; i <= (int)XA_STRAT_S10_MICRO_PULL; i++)
         if(StrategyLive((ENUM_XA_STRATEGY)i))
            n++;
      return n;
     }

   string            LiveStrategiesString() const
     {
      string out = "";
      for(int i = (int)XA_STRAT_S1_SWEEP; i <= (int)XA_STRAT_S10_MICRO_PULL; i++)
        {
         ENUM_XA_STRATEGY s = (ENUM_XA_STRATEGY)i;
         if(!StrategyLive(s))
            continue;
         if(StringLen(out) > 0)
            out += ",";
         out += XA_StrategyToString(s);
        }
      return (StringLen(out) > 0) ? out : "none";
     }

   //--- magic number encodes strategy id: attribution + filter -----
   long              MagicFor(const ENUM_XA_STRATEGY s) const
     {
      return magicBase + (long)s;
     }
  };

#endif // XAUA_CONFIG_MQH
//+------------------------------------------------------------------+
