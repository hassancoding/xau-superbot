//+------------------------------------------------------------------+
//|                                                 FeatureEngine.mqh|
//|  L4 - fixed, point-in-time feature vector for the meta-model.     |
//|  Order is FROZEN: changing it invalidates every trained model.    |
//|  24 features, float32, decision-time data only (no look-ahead).   |
//+------------------------------------------------------------------+
#ifndef XAUA_FEATUREENGINE_MQH
#define XAUA_FEATUREENGINE_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"
#include "../Broker/AccountProfile.mqh"
#include "../Context/RegimeClassifier.mqh"
#include "../Structure/StructureEngine.mqh"

#define XAUA_FEATURE_COUNT 24

class CXAFeatureEngine
  {
private:
   CXAConfig         *m_cfg;
   CXAAccountProfile *m_acp;
   CXAStructureEngine*m_st;
   string             m_symbol;
   int                m_sessionStartMinutes;

public:
                     CXAFeatureEngine()
     {
      m_cfg = NULL;
      m_acp = NULL;
      m_st = NULL;
      m_symbol = "";
      m_sessionStartMinutes = 0;
     }

   void              Bind(CXAConfig *cfg, CXAAccountProfile *acp, CXAStructureEngine *st,
                          const string symbol)
     {
      m_cfg = cfg;
      m_acp = acp;
      m_st = st;
      m_symbol = symbol;
     }

   int               Count() const { return XAUA_FEATURE_COUNT; }

   void              Names(string &out) const
     {
      out = "spread_atr,cost_r,atr1_atr5,atr_ratio,regime,session,dir,score,"
            "s_struct,s_liq,s_mom,s_loc,s_exec,rr,stop_atr,level_atr,round_atr,"
            "premium_pos,hour_sin,hour_cos,min_since_open,spread_pct,tick_age,ai_prior";
     }

   //--- build the vector; returns false when any input is invalid
   bool              Build(const SXASetup &s, const SXARegimeInfo &regime, SXAFeatures &f)
     {
      f.Reset();
      if(m_cfg == NULL || m_acp == NULL || m_st == NULL)
         return false;

      double atr1 = (regime.atrM1 > 0.0) ? regime.atrM1 : XA_ATR(m_symbol, PERIOD_M1, 14, 1);
      double atr5 = (regime.atrM5 > 0.0) ? regime.atrM5 : XA_ATR(m_symbol, PERIOD_M5, 14, 1);
      if(atr1 <= 0.0 || atr5 <= 0.0)
         return false;

      double spread = XA_Spread(m_symbol);
      if(spread <= 0.0 || !MathIsValidNumber(spread))
         return false;

      double stopDist = MathAbs(s.entry - s.stop);
      if(stopDist <= 0.0)
         return false;

      MqlDateTime dt;
      TimeToStruct(TimeGMT(), dt);
      double hour = (double)dt.hour + (double)dt.min / 60.0;

      ENUM_XA_DIR zone = XA_DIR_NONE;
      double premiumPos = 0.5;
      m_st.PremiumDiscount(zone, premiumPos);

      double roundDist = m_st.RoundNumberDistanceAtr(s.entry);
      double spreadPct = m_acp.SpreadPercentile();
      int    tickAge = XA_TickAgeSeconds(m_symbol);

      f.v[0]  = (float)(spread / atr1);
      f.v[1]  = (float)XA_Clamp(s.costR, 0.0, 2.0);
      f.v[2]  = (float)(atr1 / atr5);
      f.v[3]  = (float)(XA_Clamp(regime.atrRatio, 0.0, 4.0) / 4.0);
      f.v[4]  = (float)((double)regime.regime / 7.0);
      f.v[5]  = (float)((double)s.session / 6.0);
      f.v[6]  = (float)(s.direction == XA_DIR_BUY ? 1.0 : -1.0);
      f.v[7]  = (float)(s.score / 100.0);
      f.v[8]  = (float)(s.scoreStructure / 100.0);
      f.v[9]  = (float)(s.scoreLiquidity / 100.0);
      f.v[10] = (float)(s.scoreMomentum / 100.0);
      f.v[11] = (float)(s.scoreLocation / 100.0);
      f.v[12] = (float)(s.scoreExecution / 100.0);
      f.v[13] = (float)(XA_Clamp(s.rr, 0.0, 6.0) / 6.0);
      f.v[14] = (float)(XA_Clamp(stopDist / atr1, 0.0, 6.0) / 6.0);
      f.v[15] = (float)(XA_Clamp(MathAbs(s.entry - s.levelPrice) / atr1, 0.0, 6.0) / 6.0);
      f.v[16] = (float)(XA_Clamp(roundDist, 0.0, 4.0) / 4.0);
      f.v[17] = (float)premiumPos;
      f.v[18] = (float)MathSin(2.0 * M_PI * hour / 24.0);
      f.v[19] = (float)MathCos(2.0 * M_PI * hour / 24.0);
      f.v[20] = (float)(XA_Clamp((double)(dt.min + dt.hour * 60) / 240.0, 0.0, 1.0));
      f.v[21] = (float)((spreadPct >= 0.0) ? spreadPct / 100.0 : -1.0);
      f.v[22] = (float)(XA_Clamp((double)tickAge / 60.0, 0.0, 1.0));
      // f23: a model-INDEPENDENT prior derived from the composite score.
      //     It must never be a previous model's output: the same vector is
      //     used at gate time and again when the trade is registered, so any
      //     model output here would create train/serve skew and leakage.
      f.v[23] = (float)XA_Clamp(0.35 + 0.40 * (s.score / 100.0), 0.0, 1.0);

      // sanity: no NaN/Inf may enter the model
      for(int i = 0; i < XAUA_FEATURE_COUNT; i++)
         if(!MathIsValidNumber((double)f.v[i]))
            return false;

      f.count = XAUA_FEATURE_COUNT;
      f.valid = true;
      return true;
     }

   //--- point-in-time label helper used by the research stack ------
   // Kept in the EA for completeness; the Python stack owns labelling.
   static void       Describe()
     {
      Print("[AI] feature contract v1: 24 float32 features, frozen order");
     }
  };

#endif // XAUA_FEATUREENGINE_MQH
//+------------------------------------------------------------------+
