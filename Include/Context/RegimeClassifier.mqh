//+------------------------------------------------------------------+
//|                                             RegimeClassifier.mqh |
//|  L2 - rule-based M5 regime detection plus volatility state.      |
//|  Intent: cheap, deterministic, replayable. A statistical model   |
//|  may replace this only if it beats it out-of-sample.             |
//+------------------------------------------------------------------+
#ifndef XAUA_REGIMECLASSIFIER_MQH
#define XAUA_REGIMECLASSIFIER_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"

struct SXARegimeInfo
  {
   ENUM_XA_REGIME regime;
   double         atrM5;
   double         atrM1;
   double         atrRatio;       // current ATR / median ATR
   double         trendStrength;  // |emaFast-emaSlow| / atrM5
   double         rangeWidth;     // recent range in ATR
   double         emaFast;
   double         emaSlow;
   double         slope;          // normalised 10-bar slope
   bool           valid;
   datetime       time;

   void Reset()
     {
      regime = XA_REGIME_UNKNOWN;
      atrM5 = 0.0; atrM1 = 0.0; atrRatio = 0.0;
      trendStrength = 0.0; rangeWidth = 0.0;
      emaFast = 0.0; emaSlow = 0.0; slope = 0.0;
      valid = false; time = 0;
     }
  };

class CXARegimeClassifier
  {
private:
   string            m_symbol;
   CXAConfig        *m_cfg;
   SXARegimeInfo     m_info;
   datetime          m_lastCalc;

   //--- simple EMA over series-indexed closes ---------------------
   double            EmaOn(const double &close[], const int period, const int shift)
     {
      int n = ArraySize(close);
      if(n < period + shift + 2)
         return 0.0;
      double k = 2.0 / ((double)period + 1.0);
      // seed with SMA at the oldest point we need
      int seedIdx = MathMin(n - 1, shift + period * 4);
      double ema = close[seedIdx];
      for(int i = seedIdx - 1; i >= shift; i--)
         ema = close[i] * k + ema * (1.0 - k);
      return ema;
     }

   //--- median of the last n true ranges --------------------------
   double            MedianTR(const MqlRates &r[], const int n, const int from)
     {
      int avail = ArraySize(r);
      if(avail < from + n + 1)
         return 0.0;
      double buf[];
      ArrayResize(buf, n);
      for(int i = 0; i < n; i++)
        {
         int idx = from + i;
         double prevClose = r[idx + 1].close;
         buf[i] = MathMax(r[idx].high, prevClose) - MathMin(r[idx].low, prevClose);
        }
      ArraySort(buf);
      return buf[n / 2];
     }

public:
                     CXARegimeClassifier()
     {
      m_symbol = "";
      m_cfg = NULL;
      m_lastCalc = 0;
      m_info.Reset();
     }

   void              Bind(CXAConfig *cfg, const string symbol)
     {
      m_cfg = cfg;
      m_symbol = symbol;
     }

   void              Reset() { m_info.Reset(); m_lastCalc = 0; }

   SXARegimeInfo     Info() { return m_info; }

   //--- classify; call once per M5 bar (cheap enough per tick too) -
   bool              Classify()
     {
      MqlRates r[];
      ArraySetAsSeries(r, true);
      int copied = CopyRates(m_symbol, PERIOD_M5, 0, 220, r);
      if(copied < 60)
        {
         m_info.Reset();
         return false;
        }

      double close[];
      ArrayResize(close, copied);
      for(int i = 0; i < copied; i++)
         close[i] = r[i].close;

      double emaFast = EmaOn(close, 20, 1);
      double emaSlow = EmaOn(close, 50, 1);
      double atrM5   = XA_ATR(m_symbol, PERIOD_M5, 14, 1);
      double atrM1   = XA_ATR(m_symbol, PERIOD_M1, 14, 1);
      double medTr   = MedianTR(r, 100, 1);

      if(atrM5 <= 0.0 || medTr <= 0.0 || emaSlow <= 0.0)
        {
         m_info.Reset();
         return false;
        }

      double atrRatio = atrM5 / medTr;

      // recent 10-bar slope, normalised by ATR
      double slopeRaw = (close[1] - close[11]) / 10.0;
      double slope    = XA_SafeDiv(slopeRaw, atrM5, 0.0);

      // last 20-bar range width in ATR
      double hi = r[1].high, lo = r[1].low;
      for(int i = 2; i <= 20 && i < copied; i++)
        {
         hi = MathMax(hi, r[i].high);
         lo = MathMin(lo, r[i].low);
        }
      double rangeWidth = XA_SafeDiv(hi - lo, atrM5, 0.0);

      double trendStrength = XA_SafeDiv(MathAbs(emaFast - emaSlow), atrM5, 0.0);
      double bodyRatio = XA_SafeDiv(MathAbs(r[1].close - r[1].open),
                                    MathMax(r[1].high - r[1].low, XA_Point(m_symbol)), 0.0);

      ENUM_XA_REGIME regime = XA_REGIME_RANGE;

      // break of the prior 20-bar extreme with conviction
      bool breakUp   = (r[1].close > hi - (hi - lo) * 0.02) && bodyRatio > 0.6;
      bool breakDown = (r[1].close < lo + (hi - lo) * 0.02) && bodyRatio > 0.6;

      if(atrRatio > 2.0)
         regime = XA_REGIME_HIGH_VOL;
      else
         if(atrRatio < 0.45)
            regime = XA_REGIME_DEAD;
         else
            if(breakUp || breakDown)
               regime = XA_REGIME_BREAKOUT;
            else
               if(trendStrength > 0.8 && MathAbs(slope) > 0.15)
                  regime = (emaFast > emaSlow) ? XA_REGIME_TREND_UP : XA_REGIME_TREND_DOWN;
               else
                  if(rangeWidth < 3.0)
                     regime = XA_REGIME_RANGE;
                  else
                     if(trendStrength > 0.5)
                        regime = (emaFast > emaSlow) ? XA_REGIME_TREND_UP : XA_REGIME_TREND_DOWN;
                     else
                        regime = XA_REGIME_RANGE;

      m_info.regime        = regime;
      m_info.atrM5         = atrM5;
      m_info.atrM1         = atrM1;
      m_info.atrRatio      = atrRatio;
      m_info.trendStrength = trendStrength;
      m_info.rangeWidth    = rangeWidth;
      m_info.emaFast       = emaFast;
      m_info.emaSlow       = emaSlow;
      m_info.slope         = slope;
      m_info.valid         = true;
      m_info.time          = r[1].time;
      m_lastCalc           = TimeCurrent();
      return true;
     }

   bool              IsTrending() const
     {
      return (m_info.regime == XA_REGIME_TREND_UP || m_info.regime == XA_REGIME_TREND_DOWN);
     }

   ENUM_XA_DIR       Bias() const
     {
      if(m_info.regime == XA_REGIME_TREND_UP)
         return XA_DIR_BUY;
      if(m_info.regime == XA_REGIME_TREND_DOWN)
         return XA_DIR_SELL;
      if(m_info.valid)
         return (m_info.emaFast > m_info.emaSlow) ? XA_DIR_BUY : XA_DIR_SELL;
      return XA_DIR_NONE;
     }

   bool              IsHighVolatility() const { return (m_info.regime == XA_REGIME_HIGH_VOL); }
   bool              IsDead()           const { return (m_info.regime == XA_REGIME_DEAD); }
  };

#endif // XAUA_REGIMECLASSIFIER_MQH
//+------------------------------------------------------------------+
