//+------------------------------------------------------------------+
//|                                          S3_TrendPullback.mqh    |
//|  S3 Trend Pullback.                                              |
//|  Hypothesis: a pullback into a discount zone (FVG / structure)   |
//|  inside an established trend resumes. Regime: TREND only.        |
//|  Invalidation: structure flips (opposing BOS) or the pullback    |
//|  takes out the origin swing.                                     |
//+------------------------------------------------------------------+
#ifndef XAUA_S3_TRENDPULLBACK_MQH
#define XAUA_S3_TRENDPULLBACK_MQH

#include "StrategyBase.mqh"

class CXAStrategyTrendPullback : public CXAStrategyBase
  {
public:
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S3_TREND_PULLBACK; }
   virtual string    Name() const { return "S3_TREND_PULLBACK"; }
   virtual bool      Enabled() const { return (m_cfg != NULL && m_cfg.enableS3); }

   virtual bool      Evaluate(SXASetup &out)
     {
      out.Reset();
      out.strategy = Id();
      if(m_cfg == NULL || m_st == NULL || m_acp == NULL)
         return false;

      if(m_regime.regime != XA_REGIME_TREND_UP && m_regime.regime != XA_REGIME_TREND_DOWN)
        {
         out.note = "regime not trending";
         return false;
        }

      ENUM_XA_DIR dir = (m_regime.regime == XA_REGIME_TREND_UP) ? XA_DIR_BUY : XA_DIR_SELL;
      if(m_st.Bias() != XA_DIR_NONE && m_st.Bias() != dir)
        {
         out.note = "structure bias conflicts with regime";
         return false;
        }

      double atr = m_st.Atr();
      if(atr <= 0.0)
        {
         out.note = "no ATR";
         return false;
        }

      double bid = Bid();
      double emaFast = m_regime.emaFast;
      double emaSlow = m_regime.emaSlow;
      if(bid <= 0.0 || emaFast <= 0.0 || emaSlow <= 0.0)
        {
         out.note = "no price/ema";
         return false;
        }

      //--- pullback condition: price has retraced toward the fast EMA
      double pullbackDist = (dir == XA_DIR_BUY) ? (emaFast - bid) : (bid - emaFast);
      bool   inPullback = (pullbackDist > 0.0) && (pullbackDist < 1.6 * atr);
      if(!inPullback)
        {
         out.note = "no pullback into value";
         return false;
        }

      //--- confluence: FVG or order block in the trade direction ----
      double fvgTop = 0.0, fvgBottom = 0.0;
      int    fvgBars = -1;
      bool   hasFvg = m_st.FindFVG(dir, fvgTop, fvgBottom, fvgBars);

      double obTop = 0.0, obBottom = 0.0;
      bool   hasOb = m_st.OrderBlock(dir, obTop, obBottom);

      double zoneTop = 0.0, zoneBottom = 0.0;
      bool   inZone = false;
      if(hasFvg)
        {
         zoneTop = fvgTop;
         zoneBottom = fvgBottom;
         inZone = (bid <= zoneTop + 0.2 * atr) && (bid >= zoneBottom - 0.2 * atr);
        }
      if(!inZone && hasOb)
        {
         zoneTop = obTop;
         zoneBottom = obBottom;
         inZone = (bid <= zoneTop + 0.2 * atr) && (bid >= zoneBottom - 0.2 * atr);
        }
      if(!inZone)
        {
         out.note = "price not in a demand/supply zone";
         return false;
        }

      //--- trigger: momentum turning back with the trend -----------
      ENUM_XA_DIR dispDir = XA_DIR_NONE;
      double bodyRatio = 0.0, rangeAtr = 0.0;
      bool   disp = m_st.Displacement(dispDir, bodyRatio, rangeAtr);
      if(!disp || dispDir != dir)
        {
         out.note = "no resumption displacement";
         return false;
        }

      out.direction = dir;
      out.entry = MarketEntry(dir);
      out.levelPrice = (zoneTop + zoneBottom) * 0.5;

      double swingStop = (dir == XA_DIR_BUY) ? m_st.LastSwingLow(0) : m_st.LastSwingHigh(0);
      double buffer = 0.35 * atr;
      double stop = (dir == XA_DIR_BUY) ? swingStop - buffer : swingStop + buffer;
      // fall back to zone edge if structure stop is unusable
      if(swingStop <= 0.0 || ((dir == XA_DIR_BUY) ? stop >= out.entry : stop <= out.entry))
         stop = (dir == XA_DIR_BUY) ? zoneBottom - buffer : zoneTop + buffer;
      out.stop = stop;

      //--- scores --------------------------------------------------
      double sStruct = 78.0 + (hasOb ? 8.0 : 0.0);
      double sLiq = 50.0 + (hasFvg ? 20.0 : 0.0) + (hasOb ? 15.0 : 0.0);
      double sMom = XA_ScaleTo100(rangeAtr, 0.8, 2.2) * 0.5 + bodyRatio * 50.0;
      ENUM_XA_DIR zoneDir = XA_DIR_NONE;
      double posInRange = 0.5;
      double sLoc = 55.0;
      if(m_st.PremiumDiscount(zoneDir, posInRange))
         sLoc = (dir == XA_DIR_BUY) ? (100.0 - posInRange * 100.0) : (posInRange * 100.0);

      bool ok = Finalize(out, atr, sStruct, sLiq, sMom, sLoc);
      if(!ok)
         return false;

      out.note = StringFormat("pullback fvg=%s(%d) ob=%s zone=%.2f-%.2f",
                              hasFvg ? "yes" : "no", fvgBars, hasOb ? "yes" : "no", zoneBottom, zoneTop);
      return true;
     }
  };

#endif // XAUA_S3_TRENDPULLBACK_MQH
//+------------------------------------------------------------------+
