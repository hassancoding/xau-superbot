//+------------------------------------------------------------------+
//|                                          StrategyPerformance.mqh |
//|  L8 - live per-strategy, per-regime outcome tracker.             |
//|  Authority: DEMOTION ONLY. A strategy that loses money over a    |
//|  minimum sample is forced to shadow; nothing is ever promoted    |
//|  automatically. This is intentionally asymmetric.                |
//+------------------------------------------------------------------+
#ifndef XAUA_STRATEGYPERF_MQH
#define XAUA_STRATEGYPERF_MQH

#include "../Core/Defs.mqh"
#include "../Core/Config.mqh"

#define XAUA_STRAT_SLOTS 11
#define XAUA_REGIME_SLOTS 8

class CXAStrategyPerformance
  {
private:
   double   m_sumR[XAUA_STRAT_SLOTS][XAUA_REGIME_SLOTS];
   int      m_count[XAUA_STRAT_SLOTS][XAUA_REGIME_SLOTS];
   double   m_sumRAll[XAUA_STRAT_SLOTS];
   int      m_countAll[XAUA_STRAT_SLOTS];
   string   m_file;

   //  Tester/optimizer runs stay hermetic (gate G1 determinism); a
   //  live restart must NOT forget that a strategy was demoted.
   bool              PersistenceEnabled() const
     {
      if((bool)MQLInfoInteger(MQL_TESTER))
         return false;
      if((bool)MQLInfoInteger(MQL_OPTIMIZATION))
         return false;
      return (StringLen(m_file) > 0);
     }

   void              RebuildTotals()
     {
      for(int s = 0; s < XAUA_STRAT_SLOTS; s++)
        {
         m_sumRAll[s] = 0.0;
         m_countAll[s] = 0;
         for(int r = 0; r < XAUA_REGIME_SLOTS; r++)
           {
            m_sumRAll[s] += m_sumR[s][r];
            m_countAll[s] += m_count[s][r];
           }
        }
     }

public:
                     CXAStrategyPerformance()
     {
      m_file = "";
      for(int s = 0; s < XAUA_STRAT_SLOTS; s++)
        {
         m_sumRAll[s] = 0.0;
         m_countAll[s] = 0;
         for(int r = 0; r < XAUA_REGIME_SLOTS; r++)
           {
            m_sumR[s][r] = 0.0;
            m_count[s][r] = 0;
           }
        }
     }

   //--- load previous sessions; demotions survive a restart -------
   void              Init(CXAConfig *cfg)
     {
      if(cfg == NULL)
         return;
      m_file = cfg.logPrefix + "stratperf.csv";
      if(!PersistenceEnabled())
         return;
      if(!FileIsExist(m_file))
         return;

      int h = FileOpen(m_file, FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
      if(h == INVALID_HANDLE)
        {
         PrintFormat("[STRATPERF] cannot read %s: demotion history unavailable", m_file);
         return;
        }
      int rows = 0;
      while(!FileIsEnding(h))
        {
         string line = FileReadString(h);
         if(StringLen(line) < 5)
            continue;
         string p[];
         if(StringSplit(line, ';', p) < 4)
            continue;
         int s = (int)StringToInteger(p[0]);
         int r = (int)StringToInteger(p[1]);
         if(s <= 0 || s >= XAUA_STRAT_SLOTS || r < 0 || r >= XAUA_REGIME_SLOTS)
            continue;
         m_count[s][r] = (int)StringToInteger(p[2]);
         m_sumR[s][r] = StringToDouble(p[3]);
         rows++;
        }
      FileClose(h);
      RebuildTotals();
      if(rows > 0)
         PrintFormat("[STRATPERF] restored %d strategy/regime cells: %s", rows, Summary());
     }

   void              Persist()
     {
      if(!PersistenceEnabled())
         return;
      int h = FileOpen(m_file, FILE_WRITE | FILE_TXT | FILE_ANSI);
      if(h == INVALID_HANDLE)
         return;
      for(int s = 1; s < XAUA_STRAT_SLOTS; s++)
         for(int r = 0; r < XAUA_REGIME_SLOTS; r++)
            if(m_count[s][r] > 0)
               FileWrite(h, StringFormat("%d;%d;%d;%.4f", s, r, m_count[s][r], m_sumR[s][r]));
      FileClose(h);
     }

   void              Add(const ENUM_XA_STRATEGY strategy, const ENUM_XA_REGIME regime, const double rMultiple)
     {
      int s = (int)strategy;
      int r = (int)regime;
      if(s < 0 || s >= XAUA_STRAT_SLOTS)
         return;
      if(r < 0 || r >= XAUA_REGIME_SLOTS)
         r = 0;
      m_sumR[s][r] += rMultiple;
      m_count[s][r]++;
      m_sumRAll[s] += rMultiple;
      m_countAll[s]++;
      Persist();
     }

   int               Trades(const ENUM_XA_STRATEGY strategy) const
     {
      int s = (int)strategy;
      if(s < 0 || s >= XAUA_STRAT_SLOTS)
         return 0;
      return m_countAll[s];
     }

   double            Expectancy(const ENUM_XA_STRATEGY strategy) const
     {
      int s = (int)strategy;
      if(s < 0 || s >= XAUA_STRAT_SLOTS || m_countAll[s] <= 0)
         return 0.0;
      return m_sumRAll[s] / (double)m_countAll[s];
     }

   double            ExpectancyRegime(const ENUM_XA_STRATEGY strategy, const ENUM_XA_REGIME regime) const
     {
      int s = (int)strategy;
      int r = (int)regime;
      if(s < 0 || s >= XAUA_STRAT_SLOTS || r < 0 || r >= XAUA_REGIME_SLOTS)
         return 0.0;
      if(m_count[s][r] <= 0)
         return 0.0;
      return m_sumR[s][r] / (double)m_count[s][r];
     }

   //--- sample size of one strategy x regime cell (sizing confidence) ---
   int               TradesRegime(const ENUM_XA_STRATEGY strategy, const ENUM_XA_REGIME regime) const
     {
      int s = (int)strategy;
      int r = (int)regime;
      if(s < 0 || s >= XAUA_STRAT_SLOTS || r < 0 || r >= XAUA_REGIME_SLOTS)
         return 0;
      return m_count[s][r];
     }

   //--- demotion rule (asymmetric: only reduces activity) ---------
   bool              Degraded(const ENUM_XA_STRATEGY strategy, const int minTrades) const
     {
      int s = (int)strategy;
      if(s < 0 || s >= XAUA_STRAT_SLOTS)
         return false;
      if(m_countAll[s] < MathMax(5, minTrades))
         return false;
      double exp = m_sumRAll[s] / (double)m_countAll[s];
      return (exp < 0.0);
     }

   string            Summary() const
     {
      string s = "";
      for(int i = 1; i < XAUA_STRAT_SLOTS; i++)
        {
         if(m_countAll[i] <= 0)
            continue;
         s += StringFormat("%s:%d/%.2fR ", XA_StrategyToString((ENUM_XA_STRATEGY)i),
                           m_countAll[i], m_sumRAll[i] / (double)m_countAll[i]);
        }
      return s;
     }
  };

#endif // XAUA_STRATEGYPERF_MQH
//+------------------------------------------------------------------+
