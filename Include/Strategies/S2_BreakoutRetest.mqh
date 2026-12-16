//+------------------------------------------------------------------+
//|                                          S2_BreakoutRetest.mqh   |
//|  S2 Breakout + Retest.                                           |
//|  Hypothesis: displacement through a level plus a successful      |
//|  retest continues. Regime: BREAKOUT / TREND.                     |
//|  Invalidation: the retest fails (close back through the level).  |
//|  A missed retest is acceptable - no chasing.                     |
//+------------------------------------------------------------------+
#ifndef XAUA_S2_BREAKRETEST_MQH
#define XAUA_S2_BREAKRETEST_MQH

#include "StrategyBase.mqh"

class CXAStrategyBreakoutRetest : public CXAStrategyBase
  {
public:
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S2_BREAK_RETEST; }
   virtual string    Name() const { return "S2_BREAKOUT_RETEST"; }
   virtual bool      Enabled() const { return (m_cfg != NULL && m_cfg.enableS2); }

   virtual bool      Evaluate(SXASetup &out)
     {
      out.Reset();
      out.strategy = Id();
      if(m_cfg == NULL || m_st == NULL || m_acp == NULL)
         return false;

      if(m_regime.regime != XA_REGIME_BREAKOUT &&
         m_regime.regime != XA_REGIME_TREND_UP &&
         m_regime.regime != XA_REGIME_TREND_DOWN)
        {
         out.note = "regime not breakout/trend";
         return false;
        }

      double atr = m_st.Atr();
      if(atr <= 0.0)
        {
         out.note = "no ATR";
         return false;
        }

      //--- a structure break must exist in the trade direction ------
      ENUM_XA_DIR dir = XA_DIR_NONE;
      double level = 0.0;
      int    barsAgo = -1;

      if(m_st.BOS(XA_DIR_BUY, level, barsAgo) && m_regime.regime != XA_REGIME_TREND_DOWN)
         dir = XA_DIR_BUY;
      else
         if(m_st.BOS(XA_DIR_SELL, level, barsAgo) && m_regime.regime != XA_REGIME_TREND_UP)
            dir = XA_DIR_SELL;

      if(dir == XA_DIR_NONE || level <= 0.0)
        {
         out.note = "no BOS";
         return false;
        }
      // stale breaks are not traded
      if(barsAgo < 0 || barsAgo > 3)
        {
         out.note = "BOS too old";
         return false;
        }

      //--- displacement confirms the break -------------------------
      ENUM_XA_DIR dispDir = XA_DIR_NONE;
      double bodyRatio = 0.0, rangeAtr = 0.0;
      bool   disp = m_st.Displacement(dispDir, bodyRatio, rangeAtr);
      if(!disp || dispDir != dir)
        {
         out.note = "no aligned displacement";
         return false;
        }

      //--- retest price and current location -----------------------
      double bid = Bid();
      double ask = Ask();
      if(bid <= 0.0 || ask <= 0.0)
        {
         out.note = "no price";
         return false;
        }

      double distance = (dir == XA_DIR_BUY) ? (bid - level) : (level - bid);
      if(distance < -0.10 * atr)
        {
         out.note = "price back through the level (failed break)";
         return false;
        }

      out.direction = dir;
      out.levelPrice = level;
      out.needsRetest = m_cfg.useLimitAtRetest;

      //--- A retest is only worth arming when price can actually reach it.
      //    Until v2.60 the limit branch had no distance cap, so the arbiter
      //    could pick an S2 limit several ATR away from the market: it never
      //    filled, the scanner waited behind it, and the strategies that do
      //    fill at market were never asked. Measured in the v2.60 run: 373
      //    retest orders placed, one filled. The cap makes the retest the
      //    entry it was meant to be: a shallow return to the broken level.
      double reach = m_cfg.s2MaxRetestAtr * atr;
      if(distance > reach)
        {
         out.note = "retest out of reach";
         return false;
        }

      if(out.needsRetest)
        {
         // limit at the broken level, now inside the reachable band
         out.entry = XA_NormPrice(m_symbol, level);
        }
      else
        {
         out.entry = MarketEntry(dir);
        }

      out.stop = (dir == XA_DIR_BUY) ? level - 0.55 * atr : level + 0.55 * atr;

      //--- scores --------------------------------------------------
      double sStruct = 80.0 + XA_Clamp(rangeAtr * 8.0, 0.0, 15.0);
      double sLiq = 55.0;
      if(dir == XA_DIR_BUY && m_st.PrevDayHigh() > 0.0 &&
         MathAbs(level - m_st.PrevDayHigh()) < 0.3 * atr)
         sLiq += 30.0;
      if(dir == XA_DIR_SELL && m_st.PrevDayLow() > 0.0 &&
         MathAbs(level - m_st.PrevDayLow()) < 0.3 * atr)
         sLiq += 30.0;
      double sMom = XA_ScaleTo100(rangeAtr, 0.8, 2.2) * 0.6 + bodyRatio * 40.0;

      ENUM_XA_DIR zone = XA_DIR_NONE;
      double posInRange = 0.5;
      double sLoc = 60.0;
      if(m_st.PremiumDiscount(zone, posInRange))
         sLoc = (dir == XA_DIR_BUY) ? (posInRange < 0.5 ? 85.0 : 55.0)
                                    : (posInRange > 0.5 ? 85.0 : 55.0);

      bool ok = Finalize(out, atr, sStruct, sLiq, sMom, sLoc);
      if(!ok)
         return false;

      out.note = StringFormat("BOS level=%.2f barsAgo=%d disp=%.2f", level, barsAgo, rangeAtr);
      return true;
     }
  };

#endif // XAUA_S2_BREAKRETEST_MQH
//+------------------------------------------------------------------+
