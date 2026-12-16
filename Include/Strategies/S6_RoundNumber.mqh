//+------------------------------------------------------------------+
//|                                          S6_RoundNumber.mqh      |
//|  S6 Round-Number Reaction.                                       |
//|  Hypothesis (Osler, FX): take-profit orders cluster at round     |
//|  numbers, stops just beyond, so wicks through round levels get   |
//|  rejected. Evidence is FX-based: treat as lower confidence on    |
//|  gold and score it accordingly.                                  |
//+------------------------------------------------------------------+
#ifndef XAUA_S6_ROUNDNUMBER_MQH
#define XAUA_S6_ROUNDNUMBER_MQH

#include "StrategyBase.mqh"

class CXAStrategyRoundNumber : public CXAStrategyBase
  {
public:
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S6_ROUND_NUMBER; }
   virtual string    Name() const { return "S6_ROUND_NUMBER"; }
   virtual bool      Enabled() const { return (m_cfg != NULL && m_cfg.enableS6); }

   virtual bool      Evaluate(SXASetup &out)
     {
      out.Reset();
      out.strategy = Id();
      if(m_cfg == NULL || m_st == NULL || m_acp == NULL)
         return false;

      double atr = m_st.Atr();
      if(atr <= 0.0)
        {
         out.note = "no ATR";
         return false;
        }

      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M5, 0, 5, r) < 3)
        return false;

      double rn = m_st.NearestRoundNumber(r[1].close);
      if(rn <= 0.0)
        {
         out.note = "no round level";
         return false;
        }

      double distAtr = MathAbs(r[1].close - rn) / atr;
      if(distAtr > 0.5)
        {
         out.note = "price not near a round number";
         return false;
        }

      //--- wick through the level, close back on the origin side ----
      ENUM_XA_DIR dir = XA_DIR_NONE;
      if(r[1].high > rn && r[1].close < rn)
         dir = XA_DIR_SELL;
      else
         if(r[1].low < rn && r[1].close > rn)
            dir = XA_DIR_BUY;
      if(dir == XA_DIR_NONE)
        {
         out.note = "no rejection at the round level";
         return false;
        }

      //--- confirmation: structure shift away from the level -------
      int sweepBar = 1;
      double mssLevel = 0.0;
      bool   mss = m_st.MSS(dir, sweepBar, mssLevel);
      if(!mss)
        {
         out.note = "round-number reaction without MSS";
         return false;
        }

      out.direction = dir;
      out.entry = MarketEntry(dir);
      out.levelPrice = rn;
      double buffer = 0.30 * atr;
      out.stop = (dir == XA_DIR_BUY) ? rn - buffer : rn + buffer;

      double sStruct = 70.0;
      double sLiq = 55.0 + 25.0 * (1.0 - XA_Clamp(distAtr / 0.5, 0.0, 1.0));
      double sMom = 50.0;
      ENUM_XA_DIR zone = XA_DIR_NONE;
      double posInRange = 0.5;
      double sLoc = 55.0;
      if(m_st.PremiumDiscount(zone, posInRange))
         sLoc = (dir == XA_DIR_BUY) ? (100.0 - posInRange * 100.0) : (posInRange * 100.0);

      bool ok = Finalize(out, atr, sStruct, sLiq, sMom, sLoc);
      if(!ok)
         return false;

      out.note = StringFormat("round=%.2f dist=%.2fATR", rn, distAtr);
      return true;
     }
  };

#endif // XAUA_S6_ROUNDNUMBER_MQH
//+------------------------------------------------------------------+
