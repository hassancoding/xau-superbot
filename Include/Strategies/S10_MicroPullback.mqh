//+------------------------------------------------------------------+
//|                                          S10_MicroPullback.mqh   |
//|  S10 Micro Pullback Continuation (v2.55).                        |
//|                                                                  |
//|  Why this family exists.                                         |
//|  S1/S2/S3/S6 require a structural precondition - a liquidity       |
//|  sweep, a break-and-retest, a demand zone or a round number - and |
//|  the v2.54 funnel showed those preconditions only co-operate on   |
//|  roughly 9-10 M5 bars per session day. That is the real supply    |
//|  ceiling behind the 10-trades-per-day target, so the fix is a     |
//|  family whose footprint is the trend itself rather than a rare    |
//|  footprint in the structure.                                      |
//|                                                                  |
//|  Logic (all on closed M5 bars, no repainting):                    |
//|    1. EMA stack: fast > slow and slow rising (or the mirror).      |
//|       The stack IS the trend filter, so the signal carries its own |
//|       direction and does not depend on the regime label.          |
//|    2. Pullback: the prior bar traded into the fast EMA.            |
//|    3. Reclaim: the last closed bar closes back on the trend side   |
//|       of the fast EMA and in the trend half of its own range.      |
//|    4. Anti-chase: the close may not be further than InpS10MaxExtAtr|
//|       from the fast EMA, or the edge is already spent.             |
//|    5. Stop: beyond the two-bar extreme plus an ATR buffer, so the  |
//|       market invalidates the trade if the pullback keeps going.    |
//|                                                                  |
//|  This is the same "value pullback inside a trend" idea that the    |
//|  MQL5 expert-advisor article series documents for the trend        |
//|  continuation class, implemented without indicator handles so it   |
//|  behaves identically in the Strategy Tester.                      |
//+------------------------------------------------------------------+
#ifndef XAUA_S10_MICROPULL_MQH
#define XAUA_S10_MICROPULL_MQH

#include "StrategyBase.mqh"

class CXAStrategyMicroPullback : public CXAStrategyBase
  {
public:
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S10_MICRO_PULL; }
   virtual string    Name() const { return "S10_MICRO_PULLBACK"; }

   virtual bool      Enabled() const
     {
      return (m_cfg != NULL && m_cfg.enableS10);
     }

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

      int fast = MathMax(m_cfg.s10FastEma, 2);
      int slow = MathMax(m_cfg.s10SlowEma, fast + 2);

      double ef1 = Ema(fast, 1);
      double ef2 = Ema(fast, 2);
      double es1 = Ema(slow, 1);
      double es4 = Ema(slow, 4);
      double c1  = CloseAt(1);
      if(ef1 <= 0.0 || ef2 <= 0.0 || es1 <= 0.0 || es4 <= 0.0 || c1 <= 0.0)
        {
         out.note = "no EMA history";
         return false;
        }

      //--- 1. the EMA stack supplies both the filter and the bias ---
      bool up = (ef1 > es1) && (ef2 > es1) && (es1 > es4);
      bool dn = (ef1 < es1) && (ef2 < es1) && (es1 < es4);
      if(!up && !dn)
        {
         out.note = "EMA stack not aligned";
         return false;
        }
      ENUM_XA_DIR dir = up ? XA_DIR_BUY : XA_DIR_SELL;

      double hi1 = BarExtreme(1, true);
      double lo1 = BarExtreme(1, false);
      double hi2 = BarExtreme(2, true);
      double lo2 = BarExtreme(2, false);

      //--- 2./3. pullback into value, then reclaim of value ---------
      if(dir == XA_DIR_BUY)
        {
         if(lo2 > ef1)
           {
            out.note = "no pullback to fast EMA";
            return false;
           }
         if(c1 <= ef1)
           {
            out.note = "no reclaim of fast EMA";
            return false;
           }
         if(hi1 <= lo1)
           {
            out.note = "degenerate bar";
            return false;
           }
        }
      else
        {
         if(hi2 < ef1)
           {
            out.note = "no pullback to fast EMA";
            return false;
           }
         if(c1 >= ef1)
           {
            out.note = "no reclaim of fast EMA";
            return false;
           }
         if(hi1 <= lo1)
           {
            out.note = "degenerate bar";
            return false;
           }
        }

      //--- 4. never chase: the entry must still be near value -------
      double ext = MathAbs(c1 - ef1) / atr;
      if(ext > m_cfg.s10MaxExtAtr)
        {
         out.note = StringFormat("too extended (%.2f ATR from fast EMA)", ext);
         return false;
        }

      //--- the reclaim bar must close in the trend half of its range
      double closePos = (c1 - lo1) / (hi1 - lo1);          // 0 = low, 1 = high
      if(dir == XA_DIR_BUY && closePos < 0.5)
        {
         out.note = "weak reclaim close";
         return false;
        }
      if(dir == XA_DIR_SELL && closePos > 0.5)
        {
         out.note = "weak reclaim close";
         return false;
        }

      //--- the pullback must be a pullback, not a trend collapse ----
      double pullDepth = (dir == XA_DIR_BUY) ? (MathAbs(ef1 - lo2) / atr)
                                             : (MathAbs(hi2 - ef1) / atr);
      if(pullDepth > m_cfg.s10MaxPullAtr)
        {
         out.note = StringFormat("pullback too deep (%.2f ATR)", pullDepth);
         return false;
        }

      out.direction  = dir;
      out.entry      = MarketEntry(dir);
      out.levelPrice = ef1;

      //--- 5. structural stop beyond the two-bar extreme -----------
      double buffer = m_cfg.s10StopBufferAtr * atr;
      double stop;
      if(dir == XA_DIR_BUY)
        {
         double base = MathMin(lo1, lo2);
         stop = (base > 0.0) ? base - buffer : out.entry - atr;
         if(stop >= out.entry)
            stop = out.entry - atr;
        }
      else
        {
         double base = MathMax(hi1, hi2);
         stop = (base > 0.0) ? base + buffer : out.entry + atr;
         if(stop <= out.entry)
            stop = out.entry + atr;
        }
      out.stop = stop;

      //--- scores ---------------------------------------------------
      //  Structure = stack separation (trend quality) + pullback depth
      //  (a real touch of value beats a signal that never pulled back).
      double sep   = XA_Clamp(MathAbs(ef1 - es1) / atr, 0.0, 1.0);
      double depth = XA_Clamp(pullDepth / MathMax(m_cfg.s10MaxPullAtr, 0.01), 0.0, 1.0);
      double sStruct = 48.0 + 27.0 * sep + 15.0 * depth;

      double sLiq = 50.0;
      double lvl = 0.0, strength = 0.0;
      if(m_st.NearestOpposingLiquidity(dir, out.entry, 0, lvl, strength))
         sLiq = 45.0 + XA_Clamp(strength, 0.0, 1.0) * 45.0;

      //  Momentum = how cleanly the reclaim bar closed, plus the slope
      //  of the fast EMA over the last two closed bars.
      double slope = (dir == XA_DIR_BUY) ? (ef1 - ef2) : (ef2 - ef1);
      double sMom  = 40.0 + 35.0 * XA_Clamp(2.0 * slope / MathMax(atr, 0.01), 0.0, 1.0)
                     + 25.0 * ((dir == XA_DIR_BUY) ? closePos : (1.0 - closePos));

      //  Location: prefer buying discount / selling premium.
      ENUM_XA_DIR pdDir = XA_DIR_NONE;
      double posInRange = 0.5;
      double sLoc = 55.0;
      if(m_st.PremiumDiscount(pdDir, posInRange))
         sLoc = (dir == XA_DIR_BUY) ? (100.0 - posInRange * 100.0) : (posInRange * 100.0);

      if(!Finalize(out, atr, sStruct, sLiq, sMom, sLoc))
         return false;

      out.note = StringFormat("value pullback: %.2f ATR deep, %.2f ATR from fast EMA, stack %.2f ATR",
                              pullDepth, ext, MathAbs(ef1 - es1) / atr);
      return true;
     }
  };

#endif // XAUA_S10_MICROPULL_MQH
//+------------------------------------------------------------------+
