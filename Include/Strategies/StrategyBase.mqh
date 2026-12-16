//+------------------------------------------------------------------+
//|                                                 StrategyBase.mqh |
//|  L3 - one output contract for every strategy: SXASetup.          |
//|  Provides geometry normalisation, target selection and the       |
//|  composite score so all strategies are comparable by the Arbiter.|
//+------------------------------------------------------------------+
#ifndef XAUA_STRATEGYBASE_MQH
#define XAUA_STRATEGYBASE_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"
#include "../Broker/AccountProfile.mqh"
#include "../Context/RegimeClassifier.mqh"
#include "../Structure/StructureEngine.mqh"

class CXAStrategyBase
  {
protected:
   CXAConfig          *m_cfg;
   string              m_symbol;
   CXAStructureEngine *m_st;
   CXAAccountProfile  *m_acp;
   SXARegimeInfo       m_regime;
   ENUM_XA_SESSION     m_session;

   //--- helpers ---------------------------------------------------
   double            Ask() const { return SymbolInfoDouble(m_symbol, SYMBOL_ASK); }
   double            Bid() const { return SymbolInfoDouble(m_symbol, SYMBOL_BID); }

   double            MarketEntry(const ENUM_XA_DIR dir) const
     {
      return (dir == XA_DIR_BUY) ? Ask() : Bid();
     }

   double            BarExtreme(const int bar, const bool high) const
     {
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M5, 0, bar + 2, r) < bar + 1)
         return 0.0;
      return high ? r[bar].high : r[bar].low;
     }

   //--- series helpers for the oscillator / band strategies --------
   //  All of them read closed M5 bars through CopyRates and return
   //  0.0 when history is not available, so a caller can treat "no
   //  data" and "no signal" the same way.
   double            CloseAt(const int shift) const
     {
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(shift < 0 || CopyRates(m_symbol, PERIOD_M5, 0, shift + 1, r) < shift + 1)
         return 0.0;
      return r[shift].close;
     }

   double            Sma(const int period, const int shift) const
     {
      if(period <= 0 || shift < 0)
         return 0.0;
      int need = shift + period;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M5, 0, need, r) < need)
         return 0.0;
      double sum = 0.0;
      for(int i = 0; i < period; i++)
         sum += r[shift + i].close;
      return sum / (double)period;
     }

   double            Ema(const int period, const int shift) const
     {
      if(period <= 1 || shift < 0)
         return 0.0;
      //--- seed on a converged value: 3x the period of warm-up bars
      int need = shift + period * 3 + 1;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M5, 0, need, r) < need)
         return 0.0;
      double k = 2.0 / (period + 1.0);
      double ema = r[need - 1].close;
      for(int i = need - 2; i >= shift; i--)
        {
         if(r[i].close <= 0.0)
            continue;
         ema = r[i].close * k + ema * (1.0 - k);
        }
      return ema;
     }

   //--- rolling standard deviation of closes ----------------------
   double            Stdev(const int period, const int shift) const
     {
      if(period <= 1 || shift < 0)
         return 0.0;
      int need = shift + period;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M5, 0, need, r) < need)
         return 0.0;
      double mean = 0.0;
      for(int i = 0; i < period; i++)
         mean += r[shift + i].close;
      mean /= (double)period;
      double var = 0.0;
      for(int i = 0; i < period; i++)
        {
         double d = r[shift + i].close - mean;
         var += d * d;
        }
      return MathSqrt(var / (double)period);
     }

   double            ExecutionScore(const double atr) const
     {
      double spread = XA_Spread(m_symbol);
      if(atr <= 0.0)
         return 0.0;
      double ratio = spread / atr;
      double cap   = (m_cfg != NULL) ? m_cfg.maxSpreadAtrRatio : 0.35;
      double score = 100.0 * (1.0 - XA_Clamp(ratio / cap, 0.0, 1.0));
      return XA_Clamp(score, 0.0, 100.0);
     }

   //--- composite score: structure 30, liquidity 25, momentum 20,
   //--- location 15, execution 10 ---------------------------------
   double            CompositeScore(const double structure, const double liquidity,
                                    const double momentum, const double location,
                                    const double execution) const
     {
      double s = 0.30 * XA_Clamp(structure, 0.0, 100.0) +
                 0.25 * XA_Clamp(liquidity, 0.0, 100.0) +
                 0.20 * XA_Clamp(momentum, 0.0, 100.0) +
                 0.15 * XA_Clamp(location, 0.0, 100.0) +
                 0.10 * XA_Clamp(execution, 0.0, 100.0);
      return XA_Clamp(s, 0.0, 100.0);
     }

   //--- geometry finalisation: stops, targets, RR, cost-in-R ------
   bool              Finalize(SXASetup &s, const double atr,
                              const double sStruct, const double sLiq,
                              const double sMom, const double sLoc)
     {
      if(s.direction == XA_DIR_NONE || atr <= 0.0)
        {
         s.valid = false;
         s.note  = "no direction or no ATR";
         return false;
        }

      if(s.entry <= 0.0)
         s.entry = MarketEntry(s.direction);
      s.entry = XA_NormPrice(m_symbol, s.entry);

      double minDist = MathMax(m_cfg.minStopAtrMult * atr, m_acp.MinStopDistance());
      double stop    = XA_NormPrice(m_symbol, s.stop);
      if(stop <= 0.0)
        {
         s.valid = false;
         s.note  = "no structural stop";
         return false;
        }

      double dist = MathAbs(s.entry - stop);
      if(dist < minDist)
        {
         // widen ONLY at initial placement so noise cannot trigger it
         stop = (s.direction == XA_DIR_BUY) ? s.entry - minDist : s.entry + minDist;
         stop = XA_NormPrice(m_symbol, stop);
         dist = MathAbs(s.entry - stop);
         s.scoreStructure *= 0.9;   // penalise a widened structural stop
        }
      if(dist <= 0.0 || dist > m_cfg.maxStopAtrMult * atr)
        {
         s.valid = false;
         s.note  = "stop distance outside ATR envelope";
         return false;
        }

      //--- direction sanity: stop and targets on the correct side
      if(s.direction == XA_DIR_BUY && stop >= s.entry)
        {
         s.valid = false;
         s.note = "invalid buy stop side";
         return false;
        }
      if(s.direction == XA_DIR_SELL && stop <= s.entry)
        {
         s.valid = false;
         s.note = "invalid sell stop side";
         return false;
        }
      s.stop = stop;

      //--- targets from opposing liquidity, R-multiple fallback -----
      double lvl = 0.0, strength = 0.0;
      double spread = XA_Spread(m_symbol);
      double rrFloor = m_cfg.minRR;
      double rrCap   = MathMax(m_cfg.tpMaxR, rrFloor);

      //  TP1 must be a level that actually pays. Taking the NEAREST
      //  opposing liquidity unconditionally produced RR ~0.2 setups
      //  that could never clear InpMinRR, so no strategy could ever
      //  pass its own gate. We now walk outwards and accept the first
      //  level inside [InpMinRR, InpTpMaxR]; if none qualifies we fall
      //  back to the R-multiple target, exactly as before when no level
      //  existed at all.
      //  A target preset by a strategy (S4/S5) must clear the same
      //  envelope: a level implying more than InpTpMaxR is replaced by the
      //  nearest structural level that fits, so an unreachable TP1 cannot
      //  reach the arbiter with RR 20+.
      double presetR = (s.tp1 > 0.0) ? XA_SafeDiv(MathAbs(s.tp1 - s.entry), dist, 0.0) : 0.0;
      if(s.tp1 <= 0.0 || presetR > rrCap)
        {
         s.tp1 = 0.0;
         for(int k = 0; k < 3; k++)
           {
            if(!m_st.NearestOpposingLiquidity(s.direction, s.entry, k, lvl, strength))
               continue;
            double r = XA_SafeDiv(MathAbs(lvl - s.entry), dist, 0.0);
            bool sideOk = (s.direction == XA_DIR_BUY) ? (lvl > s.entry + spread)
                                                      : (lvl < s.entry - spread);
            if(!sideOk || r < rrFloor || r > rrCap)
               continue;
            s.tp1 = lvl;
            break;
           }
         if(s.tp1 <= 0.0)
            s.tp1 = (s.direction == XA_DIR_BUY) ? s.entry + rrFloor * dist
                                                : s.entry - rrFloor * dist;
        }
      s.tp1 = XA_NormPrice(m_symbol, s.tp1);
      bool bad1 = (s.direction == XA_DIR_BUY) ? (s.tp1 <= s.entry + spread)
                                              : (s.tp1 >= s.entry - spread);
      if(bad1)
         s.tp1 = (s.direction == XA_DIR_BUY) ? s.entry + m_cfg.minRR * dist
                                             : s.entry - m_cfg.minRR * dist;

      if(s.tp2 <= 0.0)
        {
         if(m_st.NearestOpposingLiquidity(s.direction, s.entry, 1, lvl, strength))
            s.tp2 = lvl;
         else
            s.tp2 = (s.direction == XA_DIR_BUY) ? s.entry + (m_cfg.minRR + 1.0) * dist
                                                : s.entry - (m_cfg.minRR + 1.0) * dist;
        }
      if(s.tp3 <= 0.0)
        {
         if(m_st.NearestOpposingLiquidity(s.direction, s.entry, 2, lvl, strength))
            s.tp3 = lvl;
         else
            s.tp3 = (s.direction == XA_DIR_BUY) ? s.entry + (m_cfg.minRR + 2.0) * dist
                                                : s.entry - (m_cfg.minRR + 2.0) * dist;
        }
      s.tp2 = XA_NormPrice(m_symbol, s.tp2);
      s.tp3 = XA_NormPrice(m_symbol, s.tp3);

      // keep extension ordering sane; drop levels that are not further out
      if((s.direction == XA_DIR_BUY && s.tp2 <= s.tp1) ||
         (s.direction == XA_DIR_SELL && s.tp2 >= s.tp1))
         s.tp2 = (s.direction == XA_DIR_BUY) ? s.tp1 + 1.0 * dist : s.tp1 - 1.0 * dist;
      if((s.direction == XA_DIR_BUY && s.tp3 <= s.tp2) ||
         (s.direction == XA_DIR_SELL && s.tp3 >= s.tp2))
         s.tp3 = (s.direction == XA_DIR_BUY) ? s.tp2 + 1.0 * dist : s.tp2 - 1.0 * dist;

      s.rr    = XA_SafeDiv(MathAbs(s.tp1 - s.entry), dist, 0.0);
      s.costR = m_acp.CostR(dist);
      s.targetLiquidity = s.tp1;

      double exec = ExecutionScore(atr);
      s.scoreStructure = XA_Clamp(sStruct, 0.0, 100.0);
      s.scoreLiquidity = XA_Clamp(sLiq, 0.0, 100.0);
      s.scoreMomentum  = XA_Clamp(sMom, 0.0, 100.0);
      s.scoreLocation  = XA_Clamp(sLoc, 0.0, 100.0);
      s.scoreExecution = exec;
      s.score = CompositeScore(s.scoreStructure, s.scoreLiquidity, s.scoreMomentum,
                               s.scoreLocation, s.scoreExecution);
      s.regime = m_regime.valid ? m_regime.regime : XA_REGIME_UNKNOWN;
      s.session = m_session;
      s.setupTime = TimeCurrent();
      s.valid = true;
      return true;
     }

   //--- shared init ----------------------------------------------
public:
   void              InitShared(CXAConfig *cfg, const string symbol, CXAStructureEngine *st,
                                CXAAccountProfile *acp)
     {
      m_cfg = cfg;
      m_symbol = symbol;
      m_st = st;
      m_acp = acp;
      m_session = XA_SESS_CLOSED;
      m_regime.Reset();
     }

   void              SetContext(const SXARegimeInfo &regime, const ENUM_XA_SESSION session)
     {
      m_regime = regime;
      m_session = session;
     }

   bool              m_postNews;

   void              SetPostNews(const bool v) { m_postNews = v; }

public:
                     CXAStrategyBase()
     {
      m_cfg = NULL;
      m_symbol = "";
      m_st = NULL;
      m_acp = NULL;
      m_session = XA_SESS_CLOSED;
      m_regime.Reset();
      m_postNews = false;
     }

   virtual          ~CXAStrategyBase() {}

   //--- every strategy implements these --------------------------
   virtual bool      Evaluate(SXASetup &out) { out.Reset(); return false; }
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_NONE; }
   virtual string    Name() const { return "BASE"; }
   virtual bool      Enabled() const { return false; }
  };

#endif // XAUA_STRATEGYBASE_MQH
//+------------------------------------------------------------------+
