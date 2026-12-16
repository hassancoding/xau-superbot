//+------------------------------------------------------------------+
//|                                                         Defs.mqh |
//|      XAU AI Scalper - shared enums, structs and string helpers   |
//|      No trading logic here. Header-only, include-guarded.        |
//+------------------------------------------------------------------+
#ifndef XAUA_DEFS_MQH
#define XAUA_DEFS_MQH

#define XAUA_VERSION            "2.64"
#define XAUA_COPYRIGHT          "XAU AI Scalper - broker agnostic"
#define XAUA_OBJ_PREFIX         "XAUS_"
//--- chart-object namespace for the visual layer. Kept separate from the
//--- panel namespace so a panel toggle can never delete the drawing layer
//--- (and vice versa).
#define XAUA_VIS_PREFIX         "XAUV_"
#define XAUA_MAX_CANDIDATES     8
#define XAUA_MAX_FEATURES       32
#define XAUA_ERR_PRICE          0.0

//--- trade / setup direction ---------------------------------------
enum ENUM_XA_DIR
  {
   XA_DIR_NONE = 0,   // None
   XA_DIR_BUY  = 1,   // Buy
   XA_DIR_SELL = -1   // Sell
  };

//--- strategy identifiers (magic number attribution) ---------------
enum ENUM_XA_STRATEGY
  {
   XA_STRAT_NONE             = 0,  // None
   XA_STRAT_S1_SWEEP         = 1,  // S1 Liquidity Sweep Reversal
   XA_STRAT_S2_BREAK_RETEST  = 2,  // S2 Breakout + Retest
   XA_STRAT_S3_TREND_PULLBACK= 3,  // S3 Trend Pullback
   XA_STRAT_S4_RANGE_REVERT  = 4,  // S4 Range Mean Reversion
   XA_STRAT_S5_OPENING_RANGE = 5,  // S5 Session Opening Range
   XA_STRAT_S6_ROUND_NUMBER  = 6,  // S6 Round-Number Reaction
   XA_STRAT_S7_POST_NEWS     = 7,  // S7 Post-news Continuation
   XA_STRAT_S8_OSCILLATOR    = 8,  // S8 3/10 Oscillator Pullback
   XA_STRAT_S9_BAND_REVERT   = 9,   // S9 Band Reversion
   XA_STRAT_S10_MICRO_PULL   = 10  // S10 Micro Pullback Continuation
  };

//--- market regime (L2) --------------------------------------------
enum ENUM_XA_REGIME
  {
   XA_REGIME_UNKNOWN   = 0,  // Unknown
   XA_REGIME_TREND_UP  = 1,  // Trend up
   XA_REGIME_TREND_DOWN= 2,  // Trend down
   XA_REGIME_RANGE     = 3,  // Range
   XA_REGIME_BREAKOUT  = 4,  // Breakout
   XA_REGIME_HIGH_VOL  = 5,  // High volatility
   XA_REGIME_DEAD      = 6,  // Dead market
   XA_REGIME_NEWS      = 7   // News context
  };

//--- trading session (UTC defined) ---------------------------------
enum ENUM_XA_SESSION
  {
   XA_SESS_CLOSED   = 0,  // Closed
   XA_SESS_ASIA     = 1,  // Asia
   XA_SESS_LONDON   = 2,  // London
   XA_SESS_OVERLAP  = 3,  // London/NY overlap
   XA_SESS_NY       = 4,  // New York
   XA_SESS_LATE_US  = 5,  // Late US
   XA_SESS_ROLLOVER = 6   // Rollover
  };

//--- explicit state machine states ---------------------------------
enum ENUM_XA_STATE
  {
   XA_STATE_IDLE               = 0,
   XA_STATE_SCANNING           = 1,
   XA_STATE_SETUP_DETECTED     = 2,
   XA_STATE_WAITING_CONFIRMATION = 3,
   XA_STATE_AI_VALIDATION      = 4,
   XA_STATE_RISK_VALIDATION    = 5,
   XA_STATE_EXECUTION          = 6,
   XA_STATE_POSITION_MANAGEMENT= 7,
   XA_STATE_EXIT               = 8,
   XA_STATE_COOLDOWN           = 9,
   XA_STATE_EMERGENCY_STOP     = 10,
   XA_STATE_TRADING_DISABLED   = 11
  };

//--- router cell mode ----------------------------------------------
enum ENUM_XA_CELL
  {
   XA_CELL_BLOCKED = 0,  // Blocked
   XA_CELL_SHADOW  = 1,  // Shadow (log only)
   XA_CELL_LIVE    = 2   // Live
  };

//--- trailing engine modes (A/B parameter) -------------------------
enum ENUM_XA_TRAIL
  {
   XA_TRAIL_OFF        = 0,  // Off (fixed SL/TP)
   XA_TRAIL_STRUCTURE  = 1,  // Structure trail + ATR buffer
   XA_TRAIL_ATR        = 2,  // ATR chandelier
   XA_TRAIL_BE_PLUS    = 3,  // Break-even plus costs
   XA_TRAIL_STEP_R     = 4,  // Step by R
   XA_TRAIL_TIME_DECAY = 5,  // Time-decay tightening
   XA_TRAIL_COMBINED   = 6   // Structure + BE + ATR floor
  };

//--- rejection reasons (log + telemetry) ---------------------------
enum ENUM_XA_REJECT
  {
   XA_REJ_NONE = 0,
   XA_REJ_STRATEGY_INVALID,
   XA_REJ_REGIME,
   XA_REJ_ROUTER_BLOCKED,
   XA_REJ_SCORE_LOW,
   XA_REJ_RR_LOW,
   XA_REJ_SPREAD,
   XA_REJ_COST_R,
   XA_REJ_NEWS,
   XA_REJ_SESSION,
   XA_REJ_HEALTH,
   XA_REJ_STOPS_LEVEL,
   XA_REJ_DATA_STALE,
   XA_REJ_AI_LOW_PROBABILITY,
   XA_REJ_AI_UNAVAILABLE,
   XA_REJ_RISK_LIMIT,
   XA_REJ_RISK_DAILY_LOSS,
   XA_REJ_RISK_DRAWDOWN,
   XA_REJ_RISK_CONSECUTIVE,
   XA_REJ_RISK_MAX_TRADES,
   XA_REJ_RISK_COOLDOWN,
   XA_REJ_MIN_LOT_TOO_LARGE,
   XA_REJ_MARGIN,
   XA_REJ_ORDER_CHECK,
   XA_REJ_EXEC_FAILED,
   XA_REJ_KILL_SWITCH,
   XA_REJ_ARBITER_TIE,
   XA_REJ_ARBITER_LOST,
   XA_REJ_EXPIRED,
   XA_REJ_DISABLED,
   XA_REJ_MICRO_TOXIC,        // tick microstructure / order-flow veto
   XA_REJ_MTF_CONFLICT,       // higher-timeframe opposition veto
   XA_REJ_STRATEGY_DEGRADED,  // strategy demoted to shadow by live performance
   XA_REJ_SUITABILITY,        // score above the consider floor but the market
                              // was not suitable for it (the reason is in the note)
   XA_REJ_FRICTION            // pre-trade friction guard blocked the fill
                              // (spread anomaly, weak velocity, adverse thrust)
  };

//--- one strategy output, shared contract --------------------------
struct SXASetup
  {
   bool              valid;
   ENUM_XA_STRATEGY  strategy;
   ENUM_XA_DIR       direction;
   double            entry;          // intended entry price
   double            stop;           // structural stop
   double            tp1;            // nearest opposing liquidity
   double            tp2;            // extension level 1
   double            tp3;            // extension level 2
   double            rr;             // (tp1-entry)/(entry-stop)
   double            score;          // 0..100 composite
   double            scoreStructure;
   double            scoreLiquidity;
   double            scoreMomentum;
   double            scoreLocation;
   double            scoreExecution;
   double            costR;          // round-trip cost / stop distance
   double            aiProbability;  // 0..1, 0 = not evaluated
   double            onlineProbability; // 0..1 online filter, 0 = not evaluated
   double            contextAdjust;  // asymmetric score penalty applied by gates (<=0)
   double            riskScale;      // 0..1 size multiplier decided by the suitability path
   double            riskPercentUsed;// % of equity actually risked (set by the governor)
   bool              considered;     // true = admitted through the score>floor path
   ENUM_XA_REGIME    regime;
   ENUM_XA_SESSION   session;
   datetime          setupTime;
   datetime          expiryTime;
   double            levelPrice;     // level that triggered the setup
   double            targetLiquidity;// first target reference
   bool              needsRetest;    // limit entry candidate
   string            note;

   void Reset()
     {
      valid=false; strategy=XA_STRAT_NONE; direction=XA_DIR_NONE;
      entry=0.0; stop=0.0; tp1=0.0; tp2=0.0; tp3=0.0; rr=0.0;
      score=0.0; scoreStructure=0.0; scoreLiquidity=0.0; scoreMomentum=0.0;
      scoreLocation=0.0; scoreExecution=0.0; costR=0.0; aiProbability=0.0;
      onlineProbability=0.0; contextAdjust=0.0;
      riskScale=1.0; riskPercentUsed=0.0; considered=false;
      regime=XA_REGIME_UNKNOWN; session=XA_SESS_CLOSED;
      setupTime=0; expiryTime=0; levelPrice=0.0; targetLiquidity=0.0;
      needsRetest=false; note="";
     }
  };

//--- fixed-size feature vector for the meta-model ------------------
struct SXAFeatures
  {
   float  v[XAUA_MAX_FEATURES];
   int    count;
   bool   valid;
   string names;

   void Reset()
     {
      ArrayInitialize(v,0.0f);
      count=0; valid=false; names="";
     }
  };

//--- account capability profile ------------------------------------
struct SXAAccountProfile
  {
   string  currency;
   double  equity;
   double  balance;
   double  freeMargin;
   long    leverage;
   ENUM_ACCOUNT_MARGIN_MODE marginMode;
   double  tickSize;
   double  tickValue;
   double  contractSize;
   double  volumeMin;
   double  volumeMax;
   double  volumeStep;
   long    stopsLevel;        // in points
   long    freezeLevel;       // in points
   long    digits;
   long    fillingMask;
   ENUM_SYMBOL_TRADE_EXECUTION execMode;
   bool    tradeAllowed;
   bool    expertAllowed;
   bool    isDemo;
   long    tradeMode;         // ACCOUNT_TRADE_MODE
   double  commissionPerLot;  // account currency per lot round turn (estimated)
   bool    valid;

   void Reset()
     {
      currency=""; equity=0.0; balance=0.0; freeMargin=0.0; leverage=0;
      marginMode=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
      tickSize=0.0; tickValue=0.0; contractSize=0.0;
      volumeMin=0.0; volumeMax=0.0; volumeStep=0.0;
      stopsLevel=0; freezeLevel=0; digits=0; fillingMask=0;
      execMode=SYMBOL_TRADE_EXECUTION_INSTANT;
      tradeAllowed=false; expertAllowed=false; isDemo=false; tradeMode=0;
      commissionPerLot=0.0; valid=false;
     }
  };

//--- string helpers ------------------------------------------------
string XA_StrategyToString(const ENUM_XA_STRATEGY s)
  {
   switch(s)
     {
      case XA_STRAT_S1_SWEEP:          return "S1_SWEEP";
      case XA_STRAT_S2_BREAK_RETEST:   return "S2_BREAK_RETEST";
      case XA_STRAT_S3_TREND_PULLBACK: return "S3_TREND_PULLBACK";
      case XA_STRAT_S4_RANGE_REVERT:   return "S4_RANGE_REVERT";
      case XA_STRAT_S5_OPENING_RANGE:  return "S5_OPENING_RANGE";
      case XA_STRAT_S6_ROUND_NUMBER:   return "S6_ROUND_NUMBER";
      case XA_STRAT_S7_POST_NEWS:      return "S7_POST_NEWS";
      case XA_STRAT_S8_OSCILLATOR:     return "S8_OSCILLATOR";
      case XA_STRAT_S9_BAND_REVERT:    return "S9_BAND_REVERT";
      case XA_STRAT_S10_MICRO_PULL:    return "S10_MICRO_PULLBACK";
      default:                         return "NONE";
     }
  }

string XA_RegimeToString(const ENUM_XA_REGIME r)
  {
   switch(r)
     {
      case XA_REGIME_TREND_UP:   return "TREND_UP";
      case XA_REGIME_TREND_DOWN: return "TREND_DOWN";
      case XA_REGIME_RANGE:      return "RANGE";
      case XA_REGIME_BREAKOUT:   return "BREAKOUT";
      case XA_REGIME_HIGH_VOL:   return "HIGH_VOL";
      case XA_REGIME_DEAD:       return "DEAD";
      case XA_REGIME_NEWS:       return "NEWS";
      default:                   return "UNKNOWN";
     }
  }

string XA_SessionToString(const ENUM_XA_SESSION s)
  {
   switch(s)
     {
      case XA_SESS_ASIA:     return "ASIA";
      case XA_SESS_LONDON:   return "LONDON";
      case XA_SESS_OVERLAP:  return "OVERLAP";
      case XA_SESS_NY:       return "NY";
      case XA_SESS_LATE_US:  return "LATE_US";
      case XA_SESS_ROLLOVER: return "ROLLOVER";
      default:               return "CLOSED";
     }
  }

string XA_StateToString(const ENUM_XA_STATE s)
  {
   switch(s)
     {
      case XA_STATE_IDLE:                return "IDLE";
      case XA_STATE_SCANNING:            return "SCANNING";
      case XA_STATE_SETUP_DETECTED:      return "SETUP_DETECTED";
      case XA_STATE_WAITING_CONFIRMATION:return "WAITING_CONFIRMATION";
      case XA_STATE_AI_VALIDATION:       return "AI_VALIDATION";
      case XA_STATE_RISK_VALIDATION:     return "RISK_VALIDATION";
      case XA_STATE_EXECUTION:           return "EXECUTION";
      case XA_STATE_POSITION_MANAGEMENT: return "POSITION_MANAGEMENT";
      case XA_STATE_EXIT:                return "EXIT";
      case XA_STATE_COOLDOWN:            return "COOLDOWN";
      case XA_STATE_EMERGENCY_STOP:      return "EMERGENCY_STOP";
      case XA_STATE_TRADING_DISABLED:    return "TRADING_DISABLED";
      default:                           return "UNKNOWN";
     }
  }

string XA_DirToString(const ENUM_XA_DIR d)
  {
   if(d==XA_DIR_BUY)  return "BUY";
   if(d==XA_DIR_SELL) return "SELL";
   return "NONE";
  }

string XA_RejectToString(const ENUM_XA_REJECT r)
  {
   switch(r)
     {
      case XA_REJ_NONE:                return "NONE";
      case XA_REJ_STRATEGY_INVALID:    return "STRATEGY_INVALID";
      case XA_REJ_REGIME:              return "REGIME_MISMATCH";
      case XA_REJ_ROUTER_BLOCKED:      return "ROUTER_BLOCKED";
      case XA_REJ_SCORE_LOW:           return "SCORE_LOW";
      case XA_REJ_RR_LOW:              return "RR_LOW";
      case XA_REJ_SPREAD:              return "SPREAD_GATE";
      case XA_REJ_COST_R:              return "COST_R_GATE";
      case XA_REJ_NEWS:                return "NEWS_BLACKOUT";
      case XA_REJ_SESSION:             return "SESSION_BLOCKED";
      case XA_REJ_HEALTH:              return "MARKET_HEALTH";
      case XA_REJ_STOPS_LEVEL:         return "STOPS_LEVEL";
      case XA_REJ_DATA_STALE:          return "DATA_STALE";
      case XA_REJ_AI_LOW_PROBABILITY:  return "AI_LOW_PROBABILITY";
      case XA_REJ_AI_UNAVAILABLE:      return "AI_UNAVAILABLE";
      case XA_REJ_RISK_LIMIT:          return "RISK_LIMIT";
      case XA_REJ_RISK_DAILY_LOSS:     return "RISK_DAILY_LOSS";
      case XA_REJ_RISK_DRAWDOWN:       return "RISK_DRAWDOWN";
      case XA_REJ_RISK_CONSECUTIVE:    return "RISK_CONSECUTIVE_LOSSES";
      case XA_REJ_RISK_MAX_TRADES:     return "RISK_MAX_TRADES";
      case XA_REJ_RISK_COOLDOWN:       return "RISK_COOLDOWN";
      case XA_REJ_MIN_LOT_TOO_LARGE:   return "MIN_LOT_TOO_LARGE";
      case XA_REJ_MARGIN:              return "MARGIN_INSUFFICIENT";
      case XA_REJ_ORDER_CHECK:         return "ORDER_CHECK_FAILED";
      case XA_REJ_EXEC_FAILED:         return "EXECUTION_FAILED";
      case XA_REJ_KILL_SWITCH:         return "KILL_SWITCH";
      case XA_REJ_ARBITER_TIE:         return "ARBITER_TIE";
      case XA_REJ_ARBITER_LOST:        return "ARBITER_LOST";
      case XA_REJ_EXPIRED:             return "SETUP_EXPIRED";
      case XA_REJ_DISABLED:            return "DISABLED";
      case XA_REJ_MICRO_TOXIC:         return "MICRO_TOXIC_FLOW";
      case XA_REJ_MTF_CONFLICT:        return "MTF_CONFLICT";
      case XA_REJ_STRATEGY_DEGRADED:   return "STRATEGY_DEGRADED";
      case XA_REJ_SUITABILITY:         return "NOT_SUITABLE";
      case XA_REJ_FRICTION:            return "FRICTION_GUARD";
      default:                         return "UNKNOWN";
     }
  }

#endif // XAUA_DEFS_MQH
//+------------------------------------------------------------------+
