//+------------------------------------------------------------------+
//|                                        S4_RangeMeanReversion.mqh |
//|  S4 Range Mean Reversion.                                        |
//|  Hypothesis: extremes of a well-defined range revert to the mean.|
//|  Regime: RANGE only. Invalidation: range resolves into a break.  |
//|  Failure mode to respect: a range turning into a breakout.       |
//+------------------------------------------------------------------+
#ifndef XAUA_S4_RANGEREVERT_MQH
#define XAUA_S4_RANGEREVERT_MQH

#include "StrategyBase.mqh"

class CXAStrategyRangeMeanReversion : public CXAStrategyBase
  {
public:
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S4_RANGE_REVERT; }
   virtual string    Name() const { return "S4_RANGE_REVERSION"; }
   virtual bool      Enabled() const { return (m_cfg != NULL && m_cfg.enableS4); }

   virtual bool      Evaluate(SXASetup &out)
     {
      out.Reset();
      out.strategy = Id();
      if(m_cfg == NULL || m_st == NULL || m_acp == NULL)
         return false;

      if(m_regime.regime != XA_REGIME_RANGE)
        {
         out.note = "regime not range";
         return false;
        }

      double atr = m_st.Atr();
      if(atr <= 0.0)
        {
         out.note = "no ATR";
         return false;
        }

      double hi = 0.0, lo = 0.0, widthAtr = 0.0;
      if(!m_st.RangeBound(hi, lo, widthAtr) || hi <= lo)
        {
         out.note = "no clean range extreme";
         return false;
        }

      double bid = Bid();
      if(bid <= 0.0)
        {
         out.note = "no price";
         return false;
        }

      double pos = (bid - lo) / (hi - lo);
      ENUM_XA_DIR dir = XA_DIR_NONE;
      if(pos <= 0.25)
         dir = XA_DIR_BUY;
      else
         if(pos >= 0.75)
            dir = XA_DIR_SELL;
      if(dir == XA_DIR_NONE)
        {
         out.note = "price not at a range extreme";
         return false;
        }

      //--- rejection evidence: sweep of the extreme + MSS -----------
      double level = 0.0, depthAtr = 0.0;
      int    sweepBar = -1;
      bool   sweep = m_st.Sweep(dir, level, sweepBar, depthAtr);
      double mssLevel = 0.0;
      bool   mss = (sweep && m_st.MSS(dir, sweepBar, mssLevel));
      if(!mss)
        {
         out.note = "no sweep+MSS at the extreme";
         return false;
        }

      out.direction = dir;
      out.entry = MarketEntry(dir);
      out.levelPrice = (dir == XA_DIR_BUY) ? lo : hi;
      double buffer = 0.40 * atr;
      out.stop = (dir == XA_DIR_BUY) ? lo - buffer : hi + buffer;

      // target the opposite extreme, capped by available liquidity
      double opposite = (dir == XA_DIR_BUY) ? hi : lo;
      out.tp1 = opposite;
      double lvl = 0.0, strength = 0.0;
      if(m_st.NearestOpposingLiquidity(dir, out.entry, 0, lvl, strength))
         if((dir == XA_DIR_BUY && lvl < opposite) || (dir == XA_DIR_SELL && lvl > opposite))
            out.tp1 = lvl;

      double sStruct = mss ? 85.0 : 40.0;
      double sLiq = 60.0 + 30.0 * XA_Clamp(depthAtr, 0.0, 0.6);
      double sMom = 60.0;
      double sLoc = (dir == XA_DIR_BUY) ? (100.0 - pos * 100.0) : (pos * 100.0);

      bool ok = Finalize(out, atr, sStruct, sLiq, sMom, sLoc);
      if(!ok)
         return false;

      out.note = StringFormat("range %.2f-%.2f width=%.1fATR pos=%.2f", lo, hi, widthAtr, pos);
      return true;
     }
  };

#endif // XAUA_S4_RANGEREVERT_MQH
//+------------------------------------------------------------------+
