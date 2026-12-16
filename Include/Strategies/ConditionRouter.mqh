//+------------------------------------------------------------------+
//|                                             ConditionRouter.mqh  |
//|  Blueprint 5.3 - deterministic lookup table. Which strategy may  |
//|  trade in which market condition. No discretion, no ad-hoc       |
//|  switching. A cell is LIVE only for the single enabled strategy  |
//|  that has passed the gates; everything else is SHADOW (logged).  |
//+------------------------------------------------------------------+
#ifndef XAUA_ROUTER_MQH
#define XAUA_ROUTER_MQH

#include "../Core/Defs.mqh"
#include "../Core/Config.mqh"
#include "../Context/RegimeClassifier.mqh"

class CXAConditionRouter
  {
private:
   CXAConfig        *m_cfg;

   bool              AllowedInRegime(const ENUM_XA_STRATEGY s, const SXARegimeInfo &r,
                                     const bool openingWindow) const
     {
      if(!r.valid)
         return false;

      switch(r.regime)
        {
         case XA_REGIME_HIGH_VOL:
         case XA_REGIME_DEAD:
         case XA_REGIME_NEWS:
         case XA_REGIME_UNKNOWN:
            return false;                       // no new entries at all

         case XA_REGIME_TREND_UP:
         case XA_REGIME_TREND_DOWN:
            if(s == XA_STRAT_S3_TREND_PULLBACK) return true;   // primary
            if(s == XA_STRAT_S1_SWEEP)          return true;   // with-bias sweep
            if(s == XA_STRAT_S2_BREAK_RETEST)   return true;   // continuation
            if(s == XA_STRAT_S6_ROUND_NUMBER)   return true;   // location feature
            if(s == XA_STRAT_S8_OSCILLATOR)     return true;   // EMA-filtered momentum
            if(s == XA_STRAT_S10_MICRO_PULL)    return true;   // EMA-stack value pullback
            if(s == XA_STRAT_S5_OPENING_RANGE)  return openingWindow;
            return false;                                      // S4 blocked

         case XA_REGIME_RANGE:
            if(s == XA_STRAT_S4_RANGE_REVERT)   return true;   // primary
            if(s == XA_STRAT_S1_SWEEP)          return true;   // at extremes
            if(s == XA_STRAT_S6_ROUND_NUMBER)   return true;
            if(s == XA_STRAT_S8_OSCILLATOR)     return true;   // needs an EMA trend: refused in range
            if(s == XA_STRAT_S10_MICRO_PULL)    return true;   // EMA-stack value pullback
            if(s == XA_STRAT_S9_BAND_REVERT)    return true;   // the fade family's home regime
            if(s == XA_STRAT_S10_MICRO_PULL)    return true;   // buys discount, sells premium
            return false;                                      // S2/S3 blocked

         case XA_REGIME_BREAKOUT:
            if(s == XA_STRAT_S2_BREAK_RETEST)   return true;   // after retest only
            if(s == XA_STRAT_S5_OPENING_RANGE)  return openingWindow;
            if(s == XA_STRAT_S8_OSCILLATOR)     return true;   // momentum continuation
            if(s == XA_STRAT_S10_MICRO_PULL)    return true;   // EMA-stack value pullback
            return false;                                      // S4, counter-trend S1

         default:
            return false;
        }
     }

public:
                     CXAConditionRouter() { m_cfg = NULL; }
   void              Bind(CXAConfig *cfg) { m_cfg = cfg; }

   //--- cell decision ---------------------------------------------
   ENUM_XA_CELL      Cell(const ENUM_XA_STRATEGY s, const SXARegimeInfo &regime,
                          const bool newsActive, const bool openingWindow,
                          const bool postNewsWindow) const
     {
      if(m_cfg == NULL)
         return XA_CELL_BLOCKED;
      if(!m_cfg.StrategyEnabled(s))
         return XA_CELL_BLOCKED;

      // blackout: nothing trades around news
      if(newsActive)
         return XA_CELL_BLOCKED;

      // deferred post-news strategy only inside its explicit window
      if(s == XA_STRAT_S7_POST_NEWS)
         return (postNewsWindow && m_cfg.enableS7) ? XA_CELL_SHADOW : XA_CELL_BLOCKED;

      if(!AllowedInRegime(s, regime, openingWindow))
         return XA_CELL_BLOCKED;

      if(m_cfg.StrategyLive(s))
         return XA_CELL_LIVE;

      return m_cfg.shadowAll ? XA_CELL_SHADOW : XA_CELL_BLOCKED;
     }

   string            CellToString(const ENUM_XA_CELL c) const
     {
      if(c == XA_CELL_LIVE)   return "LIVE";
      if(c == XA_CELL_SHADOW) return "SHADOW";
      return "BLOCKED";
     }
  };

#endif // XAUA_ROUTER_MQH
//+------------------------------------------------------------------+
