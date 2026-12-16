//+------------------------------------------------------------------+
//|                                              Microstructure.mqh  |
//|  L2 - tick-level execution quality and order-flow proxy.         |
//|  Purpose: avoid entries against aggressive flow and inside       |
//|  "toxic" (high-impact-per-volume) prints. Everything is derived  |
//|  from the broker's own tick stream, so it works on any feed.     |
//|  When ticks are unavailable (e.g. OHLC backtests) the module     |
//|  reports valid=false and contributes a neutral score - it never  |
//|  fabricates a signal.                                            |
//+------------------------------------------------------------------+
#ifndef XAUA_MICROSTRUCTURE_MQH
#define XAUA_MICROSTRUCTURE_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"

struct SXAMicroInfo
  {
   double   imbalance;      // (uptick vol - downtick vol) / total, -1..1
   double   tickRate;       // ticks per second
   double   spreadVelocity; // (current - window average) / average
   double   kyleLambda;     // |price change| / traded volume proxy
   double   lambdaZ;        // z-score of lambda against its own history
   double   rvShort;        // realised vol of mid returns (window)
   double   rvLong;         // realised vol over 5 windows (proxy)
   double   flowScoreBuy;   // 0..100 alignment for a long
   double   flowScoreSell;  // 0..100 alignment for a short
   bool     toxic;
   bool     valid;
   datetime time;

   void Reset()
     {
      imbalance=0.0; tickRate=0.0; spreadVelocity=0.0; kyleLambda=0.0; lambdaZ=0.0;
      rvShort=0.0; rvLong=0.0; flowScoreBuy=50.0; flowScoreSell=50.0;
      toxic=false; valid=false; time=0;
     }
  };

class CXAMicrostructure
  {
private:
   string       m_symbol;
   CXAConfig   *m_cfg;
   SXAMicroInfo m_info;
   double       m_lambdaHist[];
   double       m_rvHist[];
   datetime     m_lastUpdate;

   double            Mean(const double &a[])
     {
      int n = ArraySize(a);
      if(n <= 0)
         return 0.0;
      double s = 0.0;
      for(int i = 0; i < n; i++)
         s += a[i];
      return s / (double)n;
     }

   double            Std(const double &a[])
     {
      int n = ArraySize(a);
      if(n < 2)
         return 0.0;
      double m = Mean(a);
      double s = 0.0;
      for(int i = 0; i < n; i++)
        {
         double d = a[i] - m;
         s += d * d;
        }
      return MathSqrt(s / (double)(n - 1));
     }

public:
                     CXAMicrostructure()
     {
      m_symbol = "";
      m_cfg = NULL;
      m_lastUpdate = 0;
      m_info.Reset();
     }

   void              Bind(CXAConfig *cfg, const string symbol)
     {
      m_cfg = cfg;
      m_symbol = symbol;
      m_info.Reset();
     }

   SXAMicroInfo      Info() const { return m_info; }
   bool              IsValid() const { return m_info.valid; }

   //--- refresh from the tick stream ------------------------------
   bool              Update()
     {
      if(m_cfg == NULL)
         return false;

      // once every 5 seconds at most
      if(m_lastUpdate > 0 && TimeCurrent() - m_lastUpdate < 5)
         return m_info.valid;
      m_lastUpdate = TimeCurrent();

      MqlTick ticks[];
      ulong to   = (ulong)TimeCurrent() * 1000UL;
      ulong from = to - (ulong)MathMax(10, m_cfg.microWindowSec) * 1000UL;
      int n = CopyTicksRange(m_symbol, ticks, COPY_TICKS_ALL, from, to);
      if(n < 20)
        {
         m_info.valid = false;
         return false;
        }

      double upVol = 0.0, downVol = 0.0, totalVol = 0.0, spreadSum = 0.0;
      double firstMid = 0.0, lastMid = 0.0;
      double retSum = 0.0, retSqSum = 0.0, prevMid = 0.0;

      for(int i = 0; i < n; i++)
        {
         double mid = (ticks[i].bid + ticks[i].ask) * 0.5;
         if(mid <= 0.0)
            continue;
         if(i == 0 || firstMid <= 0.0)
            firstMid = mid;
         lastMid = mid;

         double vol = ticks[i].volume_real;
         if(vol <= 0.0)
            vol = (double)ticks[i].volume;
         if(vol <= 0.0)
            vol = 1.0;
         totalVol += vol;

         if((ticks[i].flags & TICK_FLAG_BUY) != 0)
            upVol += vol;
         else
            if((ticks[i].flags & TICK_FLAG_SELL) != 0)
               downVol += vol;

         double sp = ticks[i].ask - ticks[i].bid;
         if(sp >= 0.0)
            spreadSum += sp;

         if(prevMid > 0.0)
           {
            double r = (mid - prevMid) / prevMid;
            retSum += r;
            retSqSum += r * r;
           }
         prevMid = mid;
        }

      if(totalVol <= 0.0 || firstMid <= 0.0 || lastMid <= 0.0)
        {
         m_info.valid = false;
         return false;
        }

      double avgRet = retSum / (double)n;
      double var = MathMax(0.0, retSqSum / (double)n - avgRet * avgRet);
      double rv = MathSqrt(var);
      double imbalance = XA_SafeDiv(upVol - downVol, totalVol, 0.0);
      double priceChange = MathAbs(lastMid - firstMid);
      double lambda = XA_SafeDiv(priceChange, totalVol, 0.0);

      // rolling history for z-scores
      int hn = ArraySize(m_lambdaHist);
      if(hn < 120)
        {
         ArrayResize(m_lambdaHist, hn + 1);
         ArrayResize(m_rvHist, hn + 1);
         m_lambdaHist[hn] = lambda;
         m_rvHist[hn] = rv;
        }
      else
        {
         for(int i = 1; i < hn; i++)
           {
            m_lambdaHist[i - 1] = m_lambdaHist[i];
            m_rvHist[i - 1] = m_rvHist[i];
           }
         m_lambdaHist[hn - 1] = lambda;
         m_rvHist[hn - 1] = rv;
        }

      double lMean = Mean(m_lambdaHist);
      double lStd  = Std(m_lambdaHist);
      double lambdaZ = (lStd > 0.0) ? (lambda - lMean) / lStd : 0.0;
      double rvMean = Mean(m_rvHist);
      double rvRatio = XA_SafeDiv(rv, rvMean, 1.0);

      double avgSpread = spreadSum / (double)n;
      double curSpread = XA_Spread(m_symbol);
      double spreadVel = (avgSpread > 0.0) ? (curSpread - avgSpread) / avgSpread : 0.0;

      m_info.imbalance      = XA_Clamp(imbalance, -1.0, 1.0);
      m_info.tickRate       = (double)n / (double)MathMax(10, m_cfg.microWindowSec);
      m_info.spreadVelocity = XA_Clamp(spreadVel, -3.0, 3.0);
      m_info.kyleLambda     = lambda;
      m_info.lambdaZ        = XA_Clamp(lambdaZ, -5.0, 5.0);
      m_info.rvShort        = rv;
      m_info.rvLong         = rvRatio;
      // flow alignment: aggressive buying supports longs, selling supports shorts
      m_info.flowScoreBuy   = XA_Clamp(50.0 + 50.0 * imbalance, 0.0, 100.0);
      m_info.flowScoreSell  = XA_Clamp(50.0 - 50.0 * imbalance, 0.0, 100.0);
      m_info.toxic          = (m_info.lambdaZ > 2.0 && MathAbs(imbalance) > 0.55);
      m_info.valid          = true;
      m_info.time           = TimeCurrent();
      return true;
     }

   //--- alignment score for a direction ---------------------------
   double            FlowScore(const ENUM_XA_DIR dir) const
     {
      if(!m_info.valid)
         return 50.0;
      return (dir == XA_DIR_BUY) ? m_info.flowScoreBuy : m_info.flowScoreSell;
     }

   //--- toxic flow veto -------------------------------------------
   bool              ToxicFlow() const { return (m_info.valid && m_info.toxic); }

   bool              SpreadSpiking() const
     {
      return (m_info.valid && m_info.spreadVelocity > 0.6);
     }
  };

#endif // XAUA_MICROSTRUCTURE_MQH
//+------------------------------------------------------------------+
