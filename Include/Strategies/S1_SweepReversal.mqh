//+------------------------------------------------------------------+
//|                                           S1_SweepReversal.mqh   |
//|  S1 Liquidity Sweep Reversal (V1 baseline).                      |
//|  Hypothesis: stops beyond obvious levels are harvested, then     |
//|  price reverts after displacement and a structure shift (MSS).   |
//|  Preconditions: TREND with a bias, or RANGE extremes.            |
//|  Invalidation: no MSS after the sweep, or the sweep low/high is  |
//|  taken out again before entry.                                   |
//+------------------------------------------------------------------+
#ifndef XAUA_S1_SWEEP_MQH
#define XAUA_S1_SWEEP_MQH

#include "StrategyBase.mqh"

class CXAStrategySweepReversal : public CXAStrategyBase
  {
public:
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S1_SWEEP; }
   virtual string    Name() const { return "S1_SWEEP_REVERSAL"; }
   virtual bool      Enabled() const { return (m_cfg != NULL && m_cfg.enableS1); }

   virtual bool      Evaluate(SXASetup &out)
     {
      out.Reset();
      out.strategy = Id();
      if(m_cfg == NULL || m_st == NULL || m_acp == NULL)
         return false;

      ENUM_XA_DIR dir = XA_DIR_NONE;

      //--- direction: with the trend, or against a range extreme ----
      ENUM_XA_DIR bias = m_st.Bias();
      if(m_regime.regime == XA_REGIME_TREND_UP)
         dir = XA_DIR_BUY;
      else
         if(m_regime.regime == XA_REGIME_TREND_DOWN)
            dir = XA_DIR_SELL;
         else
            if(m_regime.regime == XA_REGIME_RANGE)
              {
               double hi = 0.0, lo = 0.0, width = 0.0;
               if(m_st.RangeBound(hi, lo, width) && hi > lo && width > 0.5)
                 {
                  double bid = Bid();
                  if(bid > 0.0)
                    {
                     double pos = (bid - lo) / (hi - lo);
                     if(pos <= 0.2)
                        dir = XA_DIR_BUY;
                     else
                        if(pos >= 0.8)
                           dir = XA_DIR_SELL;
                    }
                 }
              }
            else
               if(bias != XA_DIR_NONE && m_regime.valid)
                  dir = bias;

      if(dir == XA_DIR_NONE)
        {
         out.note = "no directional context";
         return false;
        }

      //--- the sweep is the trigger ---------------------------------
      double level = 0.0, depthAtr = 0.0;
      int    sweepBar = -1;
      if(!m_st.Sweep(dir, level, sweepBar, depthAtr))
        {
         out.note = "no sweep";
         return false;
        }

      //--- structure shift must confirm the reversal ----------------
      double mssLevel = 0.0;
      bool   mss = m_st.MSS(dir, sweepBar, mssLevel);
      if(!mss)
        {
         out.note = "sweep without MSS";
         return false;
        }

      //--- displacement scoring -------------------------------------
      ENUM_XA_DIR dispDir = XA_DIR_NONE;
      double bodyRatio = 0.0, rangeAtr = 0.0;
      bool   disp = m_st.Displacement(dispDir, bodyRatio, rangeAtr);
      bool   dispAligned = (disp && dispDir == dir);

      double atr = m_st.Atr();
      if(atr <= 0.0)
        {
         out.note = "no ATR";
         return false;
        }

      out.direction = dir;
      out.entry     = MarketEntry(dir);
      out.levelPrice = level;

      //--- invalidation: the swept extreme must still hold -----------
      //  If price traded back through the sweep wick after the sweep,
      //  the liquidity grab has failed and the setup is void.
      double sweptWick = BarExtreme(sweepBar, dir == XA_DIR_SELL);
      if(sweptWick > 0.0)
        {
         for(int i = 1; i < sweepBar; i++)
           {
            double bLow  = BarExtreme(i, false);
            double bHigh = BarExtreme(i, true);
            if(bLow <= 0.0 || bHigh <= 0.0)
               continue;
            if(dir == XA_DIR_BUY && bLow < sweptWick)
              {
               out.note = "sweep low taken out again";
               return false;
              }
            if(dir == XA_DIR_SELL && bHigh > sweptWick)
              {
               out.note = "sweep high taken out again";
               return false;
              }
           }
        }

      // stop beyond the swept extreme
      double sweepExtreme = (dir == XA_DIR_BUY) ? BarExtreme(sweepBar, false)
                                                : BarExtreme(sweepBar, true);
      if(sweepExtreme <= 0.0)
         sweepExtreme = (dir == XA_DIR_BUY) ? m_st.LastSwingLow(0) : m_st.LastSwingHigh(0);
      double buffer = 0.30 * atr;
      out.stop = (dir == XA_DIR_BUY) ? sweepExtreme - buffer : sweepExtreme + buffer;

      //--- scores ---------------------------------------------------
      double sStruct = mss ? (dispAligned ? 95.0 : 78.0) : 40.0;
      double sLiq    = 55.0 + 40.0 * XA_Clamp(depthAtr, 0.0, 0.6) +
                       (level > 0.0 ? 10.0 : 0.0);
      if(dir == XA_DIR_BUY && level > 0.0 &&
         m_st.PrevDayLow() > 0.0 && MathAbs(level - m_st.PrevDayLow()) < 0.25 * atr)
         sLiq += 10.0;
      if(dir == XA_DIR_SELL && level > 0.0 &&
         m_st.PrevDayHigh() > 0.0 && MathAbs(level - m_st.PrevDayHigh()) < 0.25 * atr)
         sLiq += 10.0;

      double sMom = dispAligned ? XA_ScaleTo100(rangeAtr, 0.6, 2.0) * 0.5 + 50.0 * bodyRatio : 45.0;

      ENUM_XA_DIR zone = XA_DIR_NONE;
      double posInRange = 0.5;
      double sLoc = 60.0;
      if(m_st.PremiumDiscount(zone, posInRange))
        {
         if(zone == dir)
            sLoc = 100.0 - MathAbs(posInRange - (dir == XA_DIR_BUY ? 0.0 : 1.0)) * 120.0;
         else
            sLoc = 35.0;
        }
      sLoc = XA_Clamp(sLoc, 0.0, 100.0);

      //--- finalise geometry and score ------------------------------
      bool ok = Finalize(out, atr, sStruct, sLiq, sMom, sLoc);
      if(!ok)
         return false;

      out.note = StringFormat("sweep=%.2f depth=%.2fATR mss=%.2f", level, depthAtr, mssLevel);
      return true;
     }
  };

#endif // XAUA_S1_SWEEP_MQH
//+------------------------------------------------------------------+
