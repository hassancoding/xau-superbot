//+------------------------------------------------------------------+
//|                                                 MarketHealth.mqh |
//|  L2 - combines feed freshness, spread stability, tick presence   |
//|  and volatility sanity into one 0..100 health score.             |
//|  Below threshold -> no new entries (hard gate, never negotiable).|
//+------------------------------------------------------------------+
#ifndef XAUA_MARKETHEALTH_MQH
#define XAUA_MARKETHEALTH_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"
#include "../Broker/AccountProfile.mqh"
#include "RegimeClassifier.mqh"

struct SXAHealth
  {
   double   score;          // 0..100
   double   freshness;      // 0..30
   double   spreadScore;    // 0..40
   double   volScore;       // 0..30
   double   spreadPoints;
   double   spreadPercentile;
   int      tickAgeSec;
   bool     stale;
   bool     valid;
   string   note;
  };

class CXAMarketHealth
  {
private:
   string            m_symbol;
   CXAConfig        *m_cfg;
   SXAHealth         m_h;
   double            m_lastSpread;
   int               m_spreadJumps;
   datetime          m_lastBar;

   double            TickRateScore()
     {
      // Use M1 tick volume as a proxy for activity; cheap and tester-safe.
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M1, 0, 5, r) < 5)
         return 0.0;
      double avgVol = 0.0;
      for(int i = 1; i <= 5; i++)
         avgVol += (double)r[i].tick_volume;
      avgVol /= 5.0;
      if(avgVol <= 1.0)
         return 0.0;
      return XA_Clamp(avgVol / 60.0, 0.0, 1.0);
     }

public:
                     CXAMarketHealth()
     {
      m_symbol = "";
      m_cfg = NULL;
      m_lastSpread = 0.0;
      m_spreadJumps = 0;
      m_lastBar = 0;
      m_h.score = 0.0;
      m_h.valid = false;
     }

   void              Bind(CXAConfig *cfg, const string symbol)
     {
      m_cfg = cfg;
      m_symbol = symbol;
     }

   //--- evaluate; refreshes once per M1 bar -----------------------
   bool              Update(CXAAccountProfile *acp, const SXARegimeInfo &regime, const bool newsActive)
     {
      if(m_cfg == NULL || acp == NULL)
         return false;

      double sp = XA_SpreadPoints(m_symbol);
      double spPrice = XA_Spread(m_symbol);

      // spread jump detection between M1 samples
      if(m_lastSpread > 0.0 && sp > m_lastSpread * 1.8 && sp > 5.0)
         m_spreadJumps++;
      if(m_spreadJumps > 3)
         m_spreadJumps = 3;
      m_lastSpread = sp;

      int age = XA_TickAgeSeconds(m_symbol);
      double pct = acp.SpreadPercentile();

      // freshness 0..30
      double fresh = 0.0;
      if(age <= 5)        fresh = 30.0;
      else if(age <= 15)  fresh = 22.0;
      else if(age <= 30)  fresh = 12.0;
      else                fresh = 0.0;

      // spread 0..40
      double spreadScore = 40.0;
      if(pct >= 0.0)
        {
         if(pct > 95.0)      spreadScore = 5.0;
         else if(pct > 85.0) spreadScore = 18.0;
         else if(pct > 70.0) spreadScore = 30.0;
        }
      else
        {
         // no history yet: absolute fallback using ATR
         double atr = XA_ATR(m_symbol, PERIOD_M1, 14, 1);
         double ratio = XA_SafeDiv(spPrice, atr, 1.0);
         if(ratio > 0.5) spreadScore = 10.0;
         else if(ratio > 0.3) spreadScore = 25.0;
        }
      if(m_spreadJumps >= 2)
         spreadScore = MathMin(spreadScore, 12.0);

      // volatility sanity 0..30
      double volScore = 30.0;
      if(regime.valid)
        {
         if(regime.regime == XA_REGIME_HIGH_VOL)   volScore = 8.0;
         if(regime.regime == XA_REGIME_DEAD)       volScore = 4.0;
         if(regime.atrRatio > 2.5)                 volScore = 0.0;
         if(regime.atrRatio < 0.35)                volScore = 0.0;
        }

      double score = fresh + spreadScore + volScore;
      if(newsActive)
         score = MathMin(score, 35.0);

      m_h.score            = score;
      m_h.freshness        = fresh;
      m_h.spreadScore      = spreadScore;
      m_h.volScore         = volScore;
      m_h.spreadPoints     = sp;
      m_h.spreadPercentile = pct;
      m_h.tickAgeSec       = age;
      m_h.stale            = (age > m_cfg.maxTickAgeSec);
      m_h.valid            = true;
      m_h.note             = "";
      return true;
     }

   SXAHealth         Health() { return m_h; }

   bool              IsHealthy(const double threshold = 55.0) const
     {
      if(!m_h.valid)
         return false;
      if(m_h.stale)
         return false;
      return (m_h.score >= threshold);
     }

   void              OnNewBar()
     {
      m_spreadJumps = MathMax(0, m_spreadJumps - 1);
     }
  };

#endif // XAUA_MARKETHEALTH_MQH
//+------------------------------------------------------------------+
