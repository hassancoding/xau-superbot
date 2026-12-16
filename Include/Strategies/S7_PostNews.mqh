//+------------------------------------------------------------------+
//|                                           S7_PostNews.mqh        |
//|  S7 Post-news Continuation.                                      |
//|  Hypothesis (Awartani et al.): gold keeps adjusting after FOMC    |
//|  shocks beyond the first minutes.                                |
//|  Status: DEFERRED (Phase 12+). Disabled by default; the router    |
//|  blocks it outside an explicit post-news window. Never chases    |
//|  the first spike - retail latency cannot compete.                |
//+------------------------------------------------------------------+
#ifndef XAUA_S7_POSTNEWS_MQH
#define XAUA_S7_POSTNEWS_MQH

#include "StrategyBase.mqh"

class CXAStrategyPostNews : public CXAStrategyBase
  {
public:
   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S7_POST_NEWS; }
   virtual string    Name() const { return "S7_POST_NEWS"; }
   virtual bool      Enabled() const { return (m_cfg != NULL && m_cfg.enableS7); }

   virtual bool      Evaluate(SXASetup &out)
     {
      out.Reset();
      out.strategy = Id();
      if(m_cfg == NULL || m_st == NULL || m_acp == NULL)
         return false;

      if(!m_postNews)
        {
         out.note = "outside post-news window";
         return false;
        }

      double atr = m_st.Atr();
      if(atr <= 0.0)
        {
         out.note = "no ATR";
         return false;
        }

      //--- delayed continuation: displacement + BOS in same direction
      ENUM_XA_DIR dispDir = XA_DIR_NONE;
      double bodyRatio = 0.0, rangeAtr = 0.0;
      if(!m_st.Displacement(dispDir, bodyRatio, rangeAtr) || rangeAtr < 1.2)
        {
         out.note = "no post-news displacement";
         return false;
        }

      double level = 0.0;
      int    barsAgo = -1;
      if(!m_st.BOS(dispDir, level, barsAgo) || barsAgo < 0 || barsAgo > 4)
        {
         out.note = "no structure continuation";
         return false;
        }

      out.direction = dispDir;
      out.entry = MarketEntry(dispDir);
      out.levelPrice = level;
      double buffer = 0.60 * atr;   // wider: post-news noise
      out.stop = (dispDir == XA_DIR_BUY) ? out.entry - 1.5 * atr - buffer
                                         : out.entry + 1.5 * atr + buffer;

      double sStruct = 70.0;
      double sLiq = 45.0;
      double sMom = XA_ScaleTo100(rangeAtr, 1.2, 3.0);
      double sLoc = 50.0;

      bool ok = Finalize(out, atr, sStruct, sLiq, sMom, sLoc);
      if(!ok)
         return false;

      out.note = StringFormat("post-news continuation range=%.2fATR", rangeAtr);
      return true;
     }
  };

#endif // XAUA_S7_POSTNEWS_MQH
//+------------------------------------------------------------------+
