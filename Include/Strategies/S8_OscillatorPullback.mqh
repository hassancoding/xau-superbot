//+------------------------------------------------------------------+
//|                                        S8_OscillatorPullback.mqh |
//|  S8 3/10 Oscillator Pullback.                                     |
//|                                                                  |
//|  Reference: MQL5 article 24280 on Linda Bradford Raschke's        |
//|  3/10 oscillator system, adapted from W. Blau's momentum          |
//|  smoothing. The oscillator is the difference between a 3-period   |
//|  and a 10-period simple average of closes. It is a fast,          |
//|  zero-centred measure of short-term momentum:                      |
//|                                                                  |
//|     osc = SMA(3) - SMA(10)      (price units)                      |
//|                                                                  |
//|  Raschke's filter is the 20-period EMA: only take an oscillator    |
//|  signal that points the same way as the prevailing short trend.    |
//|  A long therefore needs the 20 EMA to be rising, price above it,   |
//|  and the oscillator to cross up through zero after having been     |
//|  negative - the "pullback finished, momentum resumed" moment.      |
//|                                                                  |
//|  Why this belongs in this bot: the existing S1/S2/S3 strategies    |
//|  need a structural event (sweep, retest, FVG). Those are rare on    |
//|  M5 gold. The oscillator fires on ordinary trend rhythms, which    |
//|  is the trade-frequency source the bot was missing, while still    |
//|  requiring an established EMA trend and a real zero-line cross -   |
//|  not a bare crossover.                                             |
//|                                                                  |
//|  Invalidation: the oscillator cross fails, or price closes back    |
//|  through the 20 EMA against the position.                          |
//+------------------------------------------------------------------+
#ifndef XAUA_S8_OSCILLATOR_MQH
#define XAUA_S8_OSCILLATOR_MQH

#include "StrategyBase.mqh"

class CXAStrategyOscillatorPullback : public CXAStrategyBase
  {
private:
   double            Osc(const int shift) const
     {
      double fast = Sma(3, shift);
      double slow = Sma(10, shift);
      if(fast <= 0.0 || slow <= 0.0)
         return 0.0;
      return fast - slow;
     }

public:
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S8_OSCILLATOR; }
   virtual string    Name() const { return "S8_OSCILLATOR"; }

   virtual bool      Enabled() const
     {
      return (m_cfg != NULL && m_cfg.enableS8);
     }

   virtual bool      Evaluate(SXASetup &out)
     {
      out.Reset();
      out.strategy = Id();
      if(m_cfg == NULL || m_st == NULL || m_acp == NULL)
         return false;

      //--- the 20 EMA trend must exist, otherwise there is no filter
      int    emaPeriod = MathMax(m_cfg.s8EmaPeriod, 5);
      double ema1  = Ema(emaPeriod, 1);
      double ema4  = Ema(emaPeriod, 4);
      if(ema1 <= 0.0 || ema4 <= 0.0)
        {
         out.note = "no EMA";
         return false;
        }

      double atr = m_st.Atr();
      if(atr <= 0.0)
        {
         out.note = "no ATR";
         return false;
        }

      double c1 = CloseAt(1);
      double c2 = CloseAt(2);
      if(c1 <= 0.0 || c2 <= 0.0)
        {
         out.note = "no closes";
         return false;
        }

      double osc1 = Osc(1);
      double osc2 = Osc(2);
      double osc3 = Osc(3);

      //--- trend filter: EMA slope plus price on the right side -----
      bool emaRising  = (ema1 > ema4);
      bool emaFalling = (ema1 < ema4);
      bool aboveEma   = (c1 > ema1);
      bool belowEma   = (c1 < ema1);

      //--- distance guard: do not chase a stretched move ------------
      double stretch = MathAbs(c1 - ema1) / atr;
      if(stretch > m_cfg.s8MaxStretchAtr)
        {
         out.note = StringFormat("too stretched from EMA (%.2f ATR)", stretch);
         return false;
        }

      //--- trigger: zero-line cross inside the EMA trend -----------
      ENUM_XA_DIR dir = XA_DIR_NONE;
      if(emaRising && aboveEma && osc2 <= 0.0 && osc1 > 0.0)
         dir = XA_DIR_BUY;
      else if(emaFalling && belowEma && osc2 >= 0.0 && osc1 < 0.0)
         dir = XA_DIR_SELL;

      if(dir == XA_DIR_NONE)
        {
         out.note = StringFormat("no oscillator cross (osc %.3f/%.3f ema %s)",
                                 osc2, osc1, (emaRising ? "up" : (emaFalling ? "down" : "flat")));
         return false;
        }

      //--- the cross must have real amplitude, not a flat line ------
      double amplitude = MathAbs(osc1) / atr;
      if(amplitude < m_cfg.s8MinAmplitudeAtr)
        {
         out.note = StringFormat("cross too weak (%.3f ATR)", amplitude);
         return false;
        }

      //--- structure bias must not oppose the signal ---------------
      if(m_st.Bias() != XA_DIR_NONE && m_st.Bias() != dir)
        {
         out.note = "structure bias opposes the oscillator cross";
         return false;
        }

      out.direction = dir;
      out.entry     = MarketEntry(dir);
      out.levelPrice = ema1;

      //--- stop: beyond the last swing, with an ATR buffer ---------
      double swing = (dir == XA_DIR_BUY) ? m_st.LastSwingLow(0) : m_st.LastSwingHigh(0);
      double buffer = m_cfg.s8StopBufferAtr * atr;
      double stop;
      if(dir == XA_DIR_BUY)
        {
         stop = (swing > 0.0) ? swing - buffer : out.entry - atr;
         if(stop >= out.entry)
            stop = out.entry - atr;
        }
      else
        {
         stop = (swing > 0.0) ? swing + buffer : out.entry + atr;
         if(stop <= out.entry)
            stop = out.entry + atr;
        }
      out.stop = stop;

      //--- scores --------------------------------------------------
      double slopeAtr = MathAbs(ema1 - ema4) / atr;
      double sStruct  = 68.0 + XA_ScaleTo100(slopeAtr, 0.0, 0.6) * 22.0;
      double sMom     = 55.0 + XA_ScaleTo100(amplitude, 0.0, 0.5) * 30.0 +
                        XA_ScaleTo100(MathAbs(osc1 - osc2) / MathMax(atr, 1e-9), 0.0, 0.4) * 15.0;

      double sLiq = 50.0;
      double lvl = 0.0, strength = 0.0;
      if(m_st.NearestOpposingLiquidity(dir, out.entry, 0, lvl, strength))
         sLiq = 45.0 + XA_Clamp(strength, 0.0, 1.0) * 40.0;

      ENUM_XA_DIR pdDir = XA_DIR_NONE;
      double posInRange = 0.5;
      double sLoc = 55.0;
      if(m_st.PremiumDiscount(pdDir, posInRange))
         sLoc = (dir == XA_DIR_BUY) ? (100.0 - posInRange * 100.0) : (posInRange * 100.0);

      if(!Finalize(out, atr, sStruct, sLiq, sMom, sLoc))
         return false;

      out.note = StringFormat("osc %.3f->%.3f cross, ema%d slope %.3f atr, stretch %.2f, amp %.3f",
                              osc2, osc1, emaPeriod, slopeAtr, stretch, amplitude);
      return true;
     }
  };

#endif // XAUA_S8_OSCILLATOR_MQH
//+------------------------------------------------------------------+
