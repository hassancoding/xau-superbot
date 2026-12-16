//+------------------------------------------------------------------+
//|                                              MultiTimeframe.mqh  |
//|  L2 - higher-timeframe confluence (M15 + H1).                    |
//|  Intent: scalps taken against the higher-timeframe tide have a    |
//|  worse base rate. This is a filter and a score component, never  |
//|  a trigger: strategies still own their entry logic.              |
//+------------------------------------------------------------------+
#ifndef XAUA_MULTITIMEFRAME_MQH
#define XAUA_MULTITIMEFRAME_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"

struct SXAMtfInfo
  {
   double   m15Fast;
   double   m15Slow;
   double   h1Fast;
   double   h1Slow;
   double   m15Slope;     // normalised by M15 ATR
   double   h1Slope;      // normalised by H1 ATR
   bool     m15Up;
   bool     h1Up;
   bool     valid;
  };

class CXAMultiTimeframe
  {
private:
   string        m_symbol;
   CXAConfig    *m_cfg;
   SXAMtfInfo    m_info;
   datetime      m_lastCalc;

   bool              LoadEma(const ENUM_TIMEFRAMES tf, const int bars, double &fast, double &slow, double &slope)
     {
      MqlRates r[];
      ArraySetAsSeries(r, true);
      int copied = CopyRates(m_symbol, tf, 0, bars, r);
      if(copied < 70)
         return false;

      double close[];
      ArrayResize(close, copied);
      for(int i = 0; i < copied; i++)
         close[i] = r[i].close;

      double kf = 2.0 / 21.0;   // EMA20
      double ks = 2.0 / 51.0;   // EMA50
      double ef = close[copied - 1];
      double es = close[copied - 1];
      for(int i = copied - 2; i >= 1; i--)
        {
         ef = close[i] * kf + ef * (1.0 - kf);
         es = close[i] * ks + es * (1.0 - ks);
        }
      fast = ef;
      slow = es;

      double atr = XA_ATR(m_symbol, tf, 14, 1);
      double rawSlope = (close[1] - close[MathMin(11, copied - 1)]) / 10.0;
      slope = XA_SafeDiv(rawSlope, (atr > 0.0 ? atr : 1.0), 0.0);
      return (atr > 0.0);
     }

public:
                     CXAMultiTimeframe()
     {
      m_symbol = "";
      m_cfg = NULL;
      m_lastCalc = 0;
      m_info.m15Fast = 0.0; m_info.m15Slow = 0.0;
      m_info.h1Fast = 0.0;  m_info.h1Slow = 0.0;
      m_info.m15Slope = 0.0; m_info.h1Slope = 0.0;
      m_info.m15Up = false; m_info.h1Up = false;
      m_info.valid = false;
     }

   void              Bind(CXAConfig *cfg, const string symbol)
     {
      m_cfg = cfg;
      m_symbol = symbol;
      m_info.valid = false;
      m_lastCalc = 0;
     }

   SXAMtfInfo        Info() const { return m_info; }

   //--- recompute on M15 bar close --------------------------------
   bool              Update()
     {
      if(m_info.valid && m_lastCalc > 0 && TimeCurrent() - m_lastCalc < 300)
         return true;

      double f15, s15, sl15, f60, s60, sl60;
      if(!LoadEma(PERIOD_M15, 140, f15, s15, sl15))
         return m_info.valid;
      if(!LoadEma(PERIOD_H1, 140, f60, s60, sl60))
         return m_info.valid;

      m_info.m15Fast = f15;
      m_info.m15Slow = s15;
      m_info.m15Slope = sl15;
      m_info.h1Fast = f60;
      m_info.h1Slow = s60;
      m_info.h1Slope = sl60;
      m_info.m15Up = (f15 > s15);
      m_info.h1Up = (f60 > s60);
      m_info.valid = true;
      m_lastCalc = TimeCurrent();
      return true;
     }

   //--- 0..100 confluence for a direction -------------------------
   double            Alignment(const ENUM_XA_DIR dir) const
     {
      if(!m_info.valid || dir == XA_DIR_NONE)
         return 50.0;

      bool wantUp = (dir == XA_DIR_BUY);

      // each timeframe worth 50; direction and slope must agree
      double score = 0.0;

      bool m15Trend = (m_info.m15Up == wantUp);
      bool m15SlopeOk = (wantUp ? m_info.m15Slope > 0.0 : m_info.m15Slope < 0.0);
      if(m15Trend)
         score += 32.0;
      if(m15SlopeOk)
         score += 18.0 * XA_Clamp(MathAbs(m_info.m15Slope) / 0.6, 0.0, 1.0);

      bool h1Trend = (m_info.h1Up == wantUp);
      bool h1SlopeOk = (wantUp ? m_info.h1Slope > 0.0 : m_info.h1Slope < 0.0);
      if(h1Trend)
         score += 32.0;
      if(h1SlopeOk)
         score += 18.0 * XA_Clamp(MathAbs(m_info.h1Slope) / 0.6, 0.0, 1.0);

      return XA_Clamp(score, 0.0, 100.0);
     }

   //--- strong opposition: both timeframes against the trade ------
   bool              OpposesStrongly(const ENUM_XA_DIR dir) const
     {
      if(!m_info.valid || dir == XA_DIR_NONE)
         return false;
      bool wantUp = (dir == XA_DIR_BUY);
      bool against15 = (m_info.m15Up != wantUp) &&
                       (wantUp ? m_info.m15Slope < -0.2 : m_info.m15Slope > 0.2);
      bool against60 = (m_info.h1Up != wantUp) &&
                       (wantUp ? m_info.h1Slope < -0.2 : m_info.h1Slope > 0.2);
      return (against15 && against60);
     }
  };

#endif // XAUA_MULTITIMEFRAME_MQH
//+------------------------------------------------------------------+
