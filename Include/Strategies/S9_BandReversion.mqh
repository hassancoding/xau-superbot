//+------------------------------------------------------------------+
//|                                          S9_BandReversion.mqh    |
//|  S9 Statistical Band Reversion.                                  |
//|                                                                  |
//|  Reference: the band/stretch family reviewed in the MQL5 expert   |
//|  advisor article series (see also article 24516 on candlestick     |
//|  trend constraints, where the same normalised-distance idea is     |
//|  used as a regime constraint rather than a signal).               |
//|                                                                  |
//|  A close more than N standard deviations away from its own        |
//|  rolling mean is a statistically unusual event, not a trend:       |
//|                                                                  |
//|     z = (close - SMA(period)) / stdev(period)                       |
//|                                                                  |
//|  Entering AGAINST the stretch, once the last bar stops making a    |
//|  new extreme, is the counter-trend complement to S3/S8. It fires   |
//|  often because gold spends most of its M5 time inside two sigma.   |
//|                                                                  |
//|  Deliberately restricted to the RANGE regime by the router: a      |
//|  band fade inside a genuine trend is how accounts die. The stop is |
//|  structural (beyond the extreme that created the signal), so the   |
//|  trade is invalidated by the market if the stretch keeps going.    |
//+------------------------------------------------------------------+
#ifndef XAUA_S9_BANDREVERT_MQH
#define XAUA_S9_BANDREVERT_MQH

#include "StrategyBase.mqh"

class CXAStrategyBandReversion : public CXAStrategyBase
  {
public:
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S9_BAND_REVERT; }
   virtual string    Name() const { return "S9_BAND_REVERT"; }

   virtual bool      Enabled() const
     {
      return (m_cfg != NULL && m_cfg.enableS9);
     }

   virtual bool      Evaluate(SXASetup &out)
     {
      out.Reset();
      out.strategy = Id();
      if(m_cfg == NULL || m_st == NULL || m_acp == NULL)
         return false;

      if(m_regime.regime != XA_REGIME_RANGE && !m_cfg.s9AllowNonRange)
        {
         out.note = "regime not ranging";
         return false;
        }

      double atr = m_st.Atr();
      if(atr <= 0.0)
        {
         out.note = "no ATR";
         return false;
        }

      int    period = MathMax(m_cfg.s9Period, 5);
      double ma  = Sma(period, 1);
      double sd  = Stdev(period, 1);
      double c1  = CloseAt(1);
      double c2  = CloseAt(2);
      if(ma <= 0.0 || sd <= 0.0 || c1 <= 0.0 || c2 <= 0.0)
        {
         out.note = "no band data";
         return false;
        }

      double z1 = (c1 - ma) / sd;
      double z2 = (c2 - ma) / sd;

      ENUM_XA_DIR dir = XA_DIR_NONE;
      double need = m_cfg.s9BandSigma;
      if(z1 <= -need && z1 > z2)
         dir = XA_DIR_BUY;                    // stretched down, stopped stretching
      else if(z1 >= need && z1 < z2)
         dir = XA_DIR_SELL;                   // stretched up, stopped stretching

      if(dir == XA_DIR_NONE)
        {
         out.note = StringFormat("no band stretch (z %.2f/%.2f need %.1f)", z2, z1, need);
         return false;
        }

      //--- a fade must not fight a directional structure bias ------
      if(m_st.Bias() != XA_DIR_NONE && m_st.Bias() != dir)
        {
         out.note = "structure bias opposes the fade";
         return false;
        }

      //--- the stretch must be meaningful in ATR terms too ---------
      double distAtr = MathAbs(c1 - ma) / atr;
      if(distAtr < m_cfg.s9MinDistanceAtr)
        {
         out.note = StringFormat("stretch only %.2f ATR", distAtr);
         return false;
        }

      out.direction = dir;
      out.entry     = MarketEntry(dir);
      out.levelPrice = ma;

      double buffer = m_cfg.s9StopBufferAtr * atr;
      double hi = MathMax(BarExtreme(1, true), BarExtreme(2, true));
      double lo = MathMin(BarExtreme(1, false), BarExtreme(2, false));
      double stop;
      if(dir == XA_DIR_BUY)
        {
         stop = (lo > 0.0) ? lo - buffer : out.entry - atr;
         if(stop >= out.entry)
            stop = out.entry - atr;
        }
      else
        {
         stop = (hi > 0.0) ? hi + buffer : out.entry + atr;
         if(stop <= out.entry)
            stop = out.entry + atr;
        }
      out.stop = stop;

      //--- scores: a fade scores on location, never on "structure" --
      double sStruct = 58.0 + XA_ScaleTo100(MathAbs(z1) - need, 0.0, 1.5) * 10.0;
      double sLiq = 50.0;
      double lvl = 0.0, strength = 0.0;
      if(m_st.NearestOpposingLiquidity(dir, out.entry, 0, lvl, strength))
         sLiq = 45.0 + XA_Clamp(strength, 0.0, 1.0) * 45.0;
      double sMom = 50.0 + XA_ScaleTo100(MathAbs(z1 - z2), 0.0, 0.8) * 30.0;
      ENUM_XA_DIR pdDir = XA_DIR_NONE;
      double posInRange = 0.5;
      double sLoc = 55.0;
      if(m_st.PremiumDiscount(pdDir, posInRange))
         sLoc = (dir == XA_DIR_BUY) ? (100.0 - posInRange * 100.0) : (posInRange * 100.0);

      if(!Finalize(out, atr, sStruct, sLiq, sMom, sLoc))
         return false;

      out.note = StringFormat("band fade z %.2f->%.2f, %.2f ATR from mean", z2, z1, distAtr);
      return true;
     }
  };

#endif // XAUA_S9_BANDREVERT_MQH
//+------------------------------------------------------------------+
