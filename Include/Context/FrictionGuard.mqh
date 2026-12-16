//+------------------------------------------------------------------+
//|                                             FrictionGuard.mqh    |
//|  L2 (Context) - pre-trade friction gate.                         |
//|                                                                  |
//|  Reference architecture: "Why Backtested Scalpers Diverge in      |
//|  Live Trading (Part 1)" - MQL5 article 24236. The article's       |
//|  CFrictionGuard is a client-side gatekeeper that screens an       |
//|  order before dispatch on three observables only:                 |
//|                                                                  |
//|   1. spread ANOMALY vs its own recent distribution (single-pass   |
//|      Welford accumulation, then exponentially weighted variance   |
//|      with alpha = 0.002 once enough samples exist), scored as a   |
//|      Z-score - not compared to a static constant;                 |
//|   2. price VELOCITY over an event-driven rolling window (points   |
//|      per second of mid-price displacement);                       |
//|   3. the dimensionless FRICTION RATIO                            |
//|          FR = (spread + commission + slippage) / (velocity * T)   |
//|      i.e. transaction friction expressed in units of the move the |
//|      trade is expected to capture. FR > 1 means the costs exceed  |
//|      the projected move: such a trade cannot pay in expectation.  |
//|                                                                  |
//|  Four regimes are derived exactly as documented: OPTIMAL (trade), |
//|  MODERATE (trade, cheaper only), FRICTION_LOCKED and SPREAD_SPIKE  |
//|  (both block).                                                    |
//|                                                                  |
//|  Design notes for THIS bot:                                       |
//|  - Read-only with respect to trading: it can only veto, never     |
//|    promote a setup, and never changes size upwards.               |
//|  - Pre-allocated ring buffer: no ArrayResize in the tick path.    |
//|  - The Z-score is evaluated BEFORE the sample updates the         |
//|    distribution, so a liquidity gap cannot inflate its own        |
//|    baseline before being flagged (same ordering as the article).  |
//|  - An explicit bar-based velocity fallback is used when the tick  |
//|    window holds too few samples to measure velocity honestly      |
//|    (sparse feeds and the Strategy Tester's OHLC tick model).      |
//+------------------------------------------------------------------+
#ifndef XAUA_FRICTION_MQH
#define XAUA_FRICTION_MQH

#include "../Core/Defs.mqh"
#include "../Core/Config.mqh"

//--- ring buffer capacity (power of two is convenient, not required)
#define XAUA_FR_BUFFER        512
//--- Finch (2009) bias correction, per the article
#define XAUA_FR_EWMA_ALPHA    0.002
//--- minimum effective interval for a velocity measurement
#define XAUA_FR_DT_FLOOR      0.10

//--- execution regime ----------------------------------------------
enum ENUM_XA_FRICTION_REGIME
  {
   XA_FRIC_OPTIMAL = 0,   // tight spread and low friction
   XA_FRIC_MODERATE= 1,   // acceptable but not ideal
   XA_FRIC_LOCKED  = 2,   // friction / velocity blocks the trade
   XA_FRIC_SPIKE   = 3,   // statistical spread anomaly
   XA_FRIC_NONE    = 4    // guard disabled or not warmed up
  };

//--- telemetry payload, passed by const reference -------------------
struct SXAFrictionInfo
  {
   bool     valid;
   bool     warm;
   int      samples;
   double   spreadPoints;
   double   spreadMean;
   double   spreadSd;
   double   spreadZ;
   double   velocityPtsSec;     // signed mid-price velocity
   double   tickRate;           // ticks per second in the window
   double   projectedPoints;    // velocity * horizon
   double   frictionRatio;      // total friction / projected move
   double   totalFrictionPts;
   bool     fallback;           // velocity came from bars, not ticks
   ENUM_XA_FRICTION_REGIME regime;

   void Reset()
     {
      valid=false; warm=false; samples=0;
      spreadPoints=0.0; spreadMean=0.0; spreadSd=0.0; spreadZ=0.0;
      velocityPtsSec=0.0; tickRate=0.0; projectedPoints=0.0;
      frictionRatio=0.0; totalFrictionPts=0.0; fallback=false;
      regime=XA_FRIC_NONE;
     }
  };

class CXAFrictionGuard
  {
private:
   CXAConfig        *m_cfg;
   string            m_symbol;
   double            m_point;

   //--- pre-allocated tick ring buffer ----------------------------
   double            m_mid[XAUA_FR_BUFFER];
   long              m_ms[XAUA_FR_BUFFER];
   int               m_head;      // index of the newest sample
   int               m_count;

   //--- spread distribution: Welford, then EWMA variance ----------
   double            m_mean;
   double            m_m2;
   long              m_obs;
   double            m_ewmaVar;

   SXAFrictionInfo   m_info;
   int               m_lastWarmLog;

   int               Back(const int back) const
     {
      int idx = m_head - back;
      while(idx < 0)
         idx += XAUA_FR_BUFFER;
      return idx;
     }

   void              Push(const double mid, const long ts)
     {
      m_head = (m_head + 1) % XAUA_FR_BUFFER;
      m_mid[m_head] = mid;
      m_ms[m_head]  = ts;
      if(m_count < XAUA_FR_BUFFER)
         m_count++;
     }

   //--- bar-based velocity used when the tick window is too sparse --
   //  The Strategy Tester's OHLC tick model (and any thin feed) can
   //  produce a handful of ticks per minute, which is not enough to
   //  measure "points per second" honestly. Rather than blocking every
   //  trade on an unmeasurable velocity, we fall back to the realised
   //  M5 displacement per second over the last InpFrictionFallbackBars.
   double            FallbackVelocity() const
     {
      int bars = (m_cfg != NULL) ? MathMax(m_cfg.frictionFallbackBars, 2) : 3;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M5, 0, bars, r) < bars)
         return 0.0;
      double move = r[0].close - r[bars - 1].close;
      double secs = (double)(bars - 1) * 300.0;
      if(secs <= 0.0)
         return 0.0;
      return move / secs;
     }

   void              Classify(const double spreadPts, const long ts)
     {
      double windowSec = (m_cfg != NULL) ? MathMax(m_cfg.frictionWindowSec, 1.0) : 300.0;

      //--- 1. velocity over the rolling window --------------------
      int    idx = Back(0);
      double newestMid = m_mid[idx];
      double oldestMid = newestMid;
      long   oldestTs  = ts;
      int    k = 0;
      for(int i = 1; i < m_count; i++)
        {
         int j = Back(i);
         double age = (double)(ts - m_ms[j]) / 1000.0;
         if(age > windowSec)
            break;
         oldestMid = m_mid[j];
         oldestTs  = m_ms[j];
         k++;
        }

      bool   fallback = false;
      double velocity = 0.0;
      double rate     = 0.0;
      if(k >= 3)
        {
         double dt = MathMax((double)(ts - oldestTs) / 1000.0, XAUA_FR_DT_FLOOR);
         velocity = (newestMid - oldestMid) / dt;
         rate     = (double)(k + 1) / dt;
        }
      else
        {
         fallback = true;
         velocity = FallbackVelocity();
         rate     = (double)(k + 1) / MathMax(windowSec, 1.0);
        }

      //--- 2. spread Z-score, evaluated BEFORE the sample is folded
      //---    into the distribution -------------------------------
      double z = 0.0;
      bool   warm = (m_obs >= (long)((m_cfg != NULL) ? m_cfg.frictionWarmupTicks : 15));
      if(warm)
        {
         double var = (m_obs < 500) ? (m_m2 / (double)MathMax((long)1, (m_obs - 1)))
                                    : m_ewmaVar;
         double sd  = MathSqrt(MathMax(var, 0.0));
         //--- ECN accounts can compress spreads to zero: floor the
         //--- denominator so the Z-score cannot explode on a flat base
         if(m_mean <= 2.0)
            sd = MathMax(sd, 1.0);
         sd = MathMax(sd, 1e-6);
         z  = (spreadPts - m_mean) / sd;
        }

      //--- 3. friction ratio --------------------------------------
      double slippage  = (m_cfg != NULL) ? m_cfg.frictionSlippagePts : 20.0;
      double commission = (m_cfg != NULL) ? m_cfg.frictionCommissionPts : 0.0;
      double horizon   = (m_cfg != NULL) ? MathMax(m_cfg.frictionHorizonSec, 1.0) : 900.0;
      double friction  = spreadPts + commission + slippage;
      double projected = MathAbs(velocity) * horizon;
      double fr        = (projected > 0.0) ? friction / projected : 1000.0;

      //--- 4. regime ----------------------------------------------
      ENUM_XA_FRICTION_REGIME reg = XA_FRIC_OPTIMAL;
      double zLimit  = (m_cfg != NULL) ? m_cfg.frictionZLimit : 2.5;
      double hardMax = (m_cfg != NULL) ? m_cfg.frictionHardSpreadMax : 150.0;
      double maxFR   = (m_cfg != NULL) ? m_cfg.frictionMaxRatio : 0.65;
      double minVel  = (m_cfg != NULL) ? m_cfg.frictionMinVelocity : 0.10;

      if(!warm)
         reg = XA_FRIC_NONE;               // warm-up: no opinion either way
      else if(spreadPts > hardMax || z > zLimit)
         reg = XA_FRIC_SPIKE;
      else if(projected < 1e-9 || MathAbs(velocity) < minVel || fr > maxFR)
         reg = XA_FRIC_LOCKED;
      else if(z > 1.0 || fr > 0.35)
         reg = XA_FRIC_MODERATE;
      else
         reg = XA_FRIC_OPTIMAL;

      m_info.valid             = true;
      m_info.warm              = warm;
      m_info.samples           = (int)m_obs;
      m_info.spreadPoints      = spreadPts;
      m_info.spreadMean        = m_mean;
      m_info.spreadSd          = MathSqrt(MathMax((m_obs < 500) ? (m_m2 / (double)MathMax((long)1, (m_obs - 1))) : m_ewmaVar, 0.0));
      m_info.spreadZ           = z;
      m_info.velocityPtsSec    = velocity;
      m_info.tickRate          = rate;
      m_info.projectedPoints   = projected;
      m_info.frictionRatio     = fr;
      m_info.totalFrictionPts  = friction;
      m_info.fallback          = fallback;
      m_info.regime            = reg;

      //--- 5. fold the sample into the distribution AFTER scoring --
      m_obs++;
      if(m_obs < 500)
        {
         double delta = spreadPts - m_mean;
         m_mean += delta / (double)m_obs;
         m_m2   += delta * (spreadPts - m_mean);
         if(m_obs == 499)
            m_ewmaVar = (m_obs > 1) ? (m_m2 / (double)(m_obs - 1)) : 0.0;
        }
      else
        {
         double delta = spreadPts - m_mean;
         m_mean += XAUA_FR_EWMA_ALPHA * delta;
         m_ewmaVar = (1.0 - XAUA_FR_EWMA_ALPHA) * (m_ewmaVar + XAUA_FR_EWMA_ALPHA * delta * delta);
        }
     }

public:
                     CXAFrictionGuard()
     {
      m_cfg = NULL; m_symbol = ""; m_point = 0.01;
      m_head = 0; m_count = 0;
      m_mean = 0.0; m_m2 = 0.0; m_obs = 0; m_ewmaVar = 0.0;
      m_lastWarmLog = 0;
      ArrayInitialize(m_mid, 0.0);
      ArrayInitialize(m_ms, 0);
      m_info.Reset();
     }

   void              Bind(CXAConfig *cfg) { m_cfg = cfg; }

   bool              Init(const string symbol)
     {
      m_symbol = symbol;
      m_point  = SymbolInfoDouble(symbol, SYMBOL_POINT);
      if(m_point <= 0.0)
         m_point = 0.01;
      m_head = 0; m_count = 0;
      m_mean = 0.0; m_m2 = 0.0; m_obs = 0; m_ewmaVar = 0.0;
      ArrayInitialize(m_mid, 0.0);
      ArrayInitialize(m_ms, 0);
      m_info.Reset();
      return true;
     }

   bool              Enabled() const
     {
      return (m_cfg != NULL && m_cfg.useFrictionGuard);
     }

   //--- called from OnTick ----------------------------------------
   void              OnTick()
     {
      if(!Enabled())
        {
         m_info.Reset();
         return;
        }

      MqlTick t;
      if(!SymbolInfoTick(m_symbol, t))
         return;
      if(t.bid <= 0.0 || t.ask <= 0.0 || t.ask < t.bid)
         return;

      double spreadPts = (t.ask - t.bid) / m_point;
      double mid       = (t.ask + t.bid) * 0.5;
      long   ts        = (t.time_msc > 0) ? t.time_msc : (long)t.time * 1000;
      Push(mid, ts);
      Classify(spreadPts, ts);
     }

   const SXAFrictionInfo Info() const { return m_info; }

   ENUM_XA_FRICTION_REGIME Regime() const { return m_info.regime; }

   double            FrictionRatio() const { return m_info.frictionRatio; }

   bool              Ready() const { return (m_info.valid && m_info.warm); }

   string            RegimeName(const ENUM_XA_FRICTION_REGIME r) const
     {
      switch(r)
        {
         case XA_FRIC_OPTIMAL:  return "OPTIMAL";
         case XA_FRIC_MODERATE: return "MODERATE";
         case XA_FRIC_LOCKED:   return "LOCKED";
         case XA_FRIC_SPIKE:    return "SPIKE";
         default:               return "WARMUP";
        }
     }

   string            Name() const { return RegimeName(m_info.regime); }

   //--- decision ---------------------------------------------------
   //  Blocks only on the two regimes the article blocks on, plus an
   //  adverse-momentum override for the specific side being traded.
   //  Everything else is a score penalty applied by ApplyGates.
   bool              Allow(const ENUM_XA_DIR dir, string &why)
     {
      why = "";
      if(!Enabled())
         return true;
      if(!m_info.valid)
         return true;                       // no quotes yet: not our call
      if(!m_info.warm)
         return true;                       // calibration phase, per the article

      if(m_info.regime == XA_FRIC_SPIKE)
        {
         why = StringFormat("spread spike: %.0f pts, z %.2f (mean %.1f, sd %.1f)",
                            m_info.spreadPoints, m_info.spreadZ,
                            m_info.spreadMean, m_info.spreadSd);
         return false;
        }
      if(m_info.regime == XA_FRIC_LOCKED)
        {
         why = StringFormat("friction locked: FR %.2f (friction %.0f pts vs move %.0f pts, vel %.3f pts/s%s)",
                            m_info.frictionRatio, m_info.totalFrictionPts,
                            m_info.projectedPoints, m_info.velocityPtsSec,
                            m_info.fallback ? ", bar fallback" : "");
         return false;
        }

      //--- directional momentum guard: never buy into a violent down
      //--- thrust (or sell into an up thrust) on a tight spread alone
      double minVel = (m_cfg != NULL) ? m_cfg.frictionMinVelocity : 0.10;
      double thrust = MathMax(minVel * 3.0, 0.30);
      if(dir == XA_DIR_BUY && m_info.velocityPtsSec < -thrust)
        {
         why = StringFormat("adverse thrust: velocity %.3f pts/s against a buy", m_info.velocityPtsSec);
         return false;
        }
      if(dir == XA_DIR_SELL && m_info.velocityPtsSec > thrust)
        {
         why = StringFormat("adverse thrust: velocity %.3f pts/s against a sell", m_info.velocityPtsSec);
         return false;
        }
      return true;
     }

   //--- 0..1 penalty for the MODERATE regime (score trim only) -----
   double            Penalty() const
     {
      if(!m_info.valid || !m_info.warm)
         return 0.0;
      if(m_info.regime == XA_FRIC_OPTIMAL)
         return 0.0;
      if(m_info.regime == XA_FRIC_MODERATE)
         return XA_Clamp(m_info.frictionRatio / 0.65, 0.0, 1.0);
      return 1.0;
     }

   string            Describe() const
     {
      if(!Enabled())
         return "friction guard off";
      if(!m_info.valid)
         return "friction guard: no quotes";
      if(!m_info.warm)
         return StringFormat("friction %s (%d/%d calibration ticks)",
                             RegimeName(m_info.regime), m_info.samples,
                             (m_cfg != NULL) ? (int)m_cfg.frictionWarmupTicks : 15);
      return StringFormat("%s | spread %.0f z %.2f | vel %.2f pts/s | FR %.2f",
                          RegimeName(m_info.regime), m_info.spreadPoints,
                          m_info.spreadZ, m_info.velocityPtsSec, m_info.frictionRatio);
     }
  };

#endif // XAUA_FRICTION_MQH
//+------------------------------------------------------------------+
