//+------------------------------------------------------------------+
//|                                        VolatilityEstimator.mqh   |
//|  L2 (Context) - range-based volatility, Garman-Klass.            |
//|                                                                  |
//|  Reference: MQL5 article 24839 on the Garman-Klass estimator.     |
//|  Close-to-close volatility only uses the last price of a bar, so   |
//|  it discards the high, the low and the opening auction. Garman-    |
//|  Klass is roughly 5-7x more efficient on the same bars:            |
//|                                                                  |
//|     var_bar = 0.5*ln(H/L)^2 - (2*ln2 - 1)*ln(C/O)^2                |
//|                                                                  |
//|  Averaged over N bars it gives a volatility level; dividing it by  |
//|  its own slow reference gives a dimensionless SQUEEZE / EXPANSION  |
//|  ratio, which is what this module exposes.                        |
//|                                                                  |
//|  Use in this bot: the ratio is context only. A continuation setup  |
//|  entered during a volatility contraction, or a mean-reversion      |
//|  setup entered during a violent expansion, is exactly the trade    |
//|  that looks fine on M5 structure and then has no follow-through.   |
//|  The estimator applies an asymmetric PENALTY in that case; it can  |
//|  never raise a score, so the gate chain stays monotone.            |
//+------------------------------------------------------------------+
#ifndef XAUA_GARMAN_KLASS_MQH
#define XAUA_GARMAN_KLASS_MQH

#include "../Core/Defs.mqh"
#include "../Core/Config.mqh"

class CXAGarmanKlass
  {
private:
   CXAConfig        *m_cfg;
   string            m_symbol;
   double            m_sigma;      // sqrt of mean GK variance (price units)
   double            m_reference;  // slow EMA of sigma
   double            m_ratio;      // sigma / reference
   bool              m_valid;
   datetime          m_lastBar;

public:
                     CXAGarmanKlass()
     {
      m_cfg = NULL; m_symbol = "";
      m_sigma = 0.0; m_reference = 0.0; m_ratio = 1.0;
      m_valid = false; m_lastBar = 0;
     }

   void              Bind(CXAConfig *cfg, const string symbol)
     {
      m_cfg = cfg;
      m_symbol = symbol;
      m_sigma = 0.0; m_reference = 0.0; m_ratio = 1.0;
      m_valid = false; m_lastBar = 0;
     }

   bool              Enabled() const
     {
      return (m_cfg != NULL && m_cfg.useGarmanKlass);
     }

   //--- recompute on a new M5 bar (cheap, but not per tick) --------
   void              Update()
     {
      if(!Enabled())
        {
         m_valid = false;
         return;
        }

      int period = (m_cfg != NULL) ? MathMax(m_cfg.gkPeriod, 5) : 20;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M5, 0, period + 1, r) < period)
        {
         m_valid = false;
         return;
        }
      if(m_lastBar == r[0].time && m_valid)
         return;
      m_lastBar = r[0].time;

      const double k = 2.0 * MathLog(2.0) - 1.0;   // 0.3863
      double sum = 0.0;
      int    used = 0;
      //--- bar 0 is still forming: use completed bars only ----------
      for(int i = 1; i <= period; i++)
        {
         double o = r[i].open;
         double h = r[i].high;
         double l = r[i].low;
         double c = r[i].close;
         if(o <= 0.0 || h <= 0.0 || l <= 0.0 || c <= 0.0 || h < l)
            continue;
         double hl = MathLog(h / l);
         double co = MathLog(c / o);
         double v  = 0.5 * hl * hl - k * co * co;
         if(v < 0.0)
            v = 0.0;                              // estimator is not guaranteed positive
         sum += v;
         used++;
        }
      if(used < 3)
        {
         m_valid = false;
         return;
        }

      m_sigma = MathSqrt(sum / (double)used);

      //--- slow reference: EMA of sigma with a long memory ----------
      int refPeriod = (m_cfg != NULL) ? MathMax(m_cfg.gkReferencePeriod, period) : 200;
      double alpha = 2.0 / (MathMax(refPeriod, 2.0) + 1.0);
      if(m_reference <= 0.0)
         m_reference = m_sigma;
      else
         m_reference = m_reference + alpha * (m_sigma - m_reference);

      m_ratio = (m_reference > 0.0) ? m_sigma / m_reference : 1.0;
      m_valid = true;
     }

   bool              Valid() const { return m_valid; }

   double            Sigma() const { return m_sigma; }

   double            Ratio() const { return m_ratio; }

   bool              Squeeze() const
     {
      return (m_valid && m_cfg != NULL && m_ratio < m_cfg.gkSqueezeRatio);
     }

   bool              Expansion() const
     {
      return (m_valid && m_cfg != NULL && m_ratio > m_cfg.gkExpansionRatio);
     }

   //--- asymmetric score trim: 0 = no opinion --------------------
   //  Continuation strategies need volatility to be expanding or at
   //  least normal; fades need it to be contracting or normal. The
   //  wrong pairing loses points, nothing ever gains.
   double            Penalty(const ENUM_XA_STRATEGY s) const
     {
      if(!m_valid || m_cfg == NULL)
         return 0.0;

      bool continuation = (s == XA_STRAT_S2_BREAK_RETEST ||
                           s == XA_STRAT_S3_TREND_PULLBACK ||
                           s == XA_STRAT_S8_OSCILLATOR ||
                           s == XA_STRAT_S1_SWEEP);
      bool reversion    = (s == XA_STRAT_S4_RANGE_REVERT ||
                           s == XA_STRAT_S9_BAND_REVERT ||
                           s == XA_STRAT_S6_ROUND_NUMBER);

      if(continuation && Squeeze())
         return m_cfg.gkPenaltyPoints * XA_Clamp((1.0 - m_ratio) * 2.0, 0.0, 1.0);
      if(reversion && Expansion())
         return m_cfg.gkPenaltyPoints * XA_Clamp((m_ratio - 1.0), 0.0, 1.0);
      return 0.0;
     }

   string            Describe() const
     {
      if(!Enabled())
         return "GK off";
      if(!m_valid)
         return "GK no data";
      string tag = "normal";
      if(Squeeze())
         tag = "squeeze";
      else if(Expansion())
         tag = "expansion";
      return StringFormat("GK %s x%.2f (sigma %.3f)", tag, m_ratio, m_sigma);
     }
  };

#endif // XAUA_GARMAN_KLASS_MQH
//+------------------------------------------------------------------+
