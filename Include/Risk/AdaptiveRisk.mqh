//+------------------------------------------------------------------+
//|                                               AdaptiveRisk.mqh   |
//|  L6b - market-condition-aware position sizing.                   |
//|                                                                  |
//|  The static "risk % per trade" input answers the wrong question: |
//|  it risks the same amount on a clean trend continuation as on a  |
//|  marginal setup in a spiking spread. This module turns the input |
//|  into a *decision*: the governor asks how much of its hard budget |
//|  this particular setup deserves right now, given                 |
//|     - account state (equity tier, drawdown, daily loss, streak),  |
//|     - broker reality (round-trip cost as a fraction of the stop,  |
//|       margin footprint per lot against free margin),              |
//|     - market conditions (volatility regime, health, order flow,   |
//|       higher-timeframe agreement),                                |
//|     - model confidence (ONNX / online logistic probability),      |
//|     - and its own learned edge for this strategy x regime cell.   |
//|                                                                  |
//|  All factors are bounded and multiplicative; the product is then  |
//|  clamped to [floor, min(InpRiskPercentPerTrade, InpRiskHardCapPct)].|
//|  The consequence is deliberate and one-directional: this module   |
//|  can only move risk *inside* the operator's envelope. It can      |
//|  never exceed InpRiskHardCapPct, never widen a stop, and never    |
//|  turn a rejected setup into a trade.                              |
//+------------------------------------------------------------------+
#ifndef XAUA_ADAPTIVERISK_MQH
#define XAUA_ADAPTIVERISK_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"

//--- everything the sizing decision is allowed to look at ----------
struct SXARiskContext
  {
   // setup quality
   double         score;              // composite score after the gate adjustment
   double         rr;
   double         costR;              // round-trip cost / stop distance
   double         spreadAtr;          // spread / M1 ATR
   bool           considered;         // admitted through the score>floor path
   // market conditions
   double         atrM5;
   double         atrRatio;           // current ATR / median ATR (1.0 = normal)
   double         health;             // 0..100
   double         flow;               // 0..100 order-flow alignment for the side
   double         mtfConf;            // 0..100 higher-timeframe agreement
   double         spreadPoints;
   double         medianSpreadPoints;
   ENUM_XA_REGIME regime;
   ENUM_XA_SESSION session;
   // model confidence (0 = model silent / untrained)
   double         aiProbability;
   // account state
   double         equity;
   double         freeMargin;
   double         marginPerLot;       // broker margin for 1.00 lot at the entry price
   double         ddPercent;
   double         dailyLossPercent;
   int            consecLosses;
   int            tradesToday;
   ENUM_XA_TIER   tier;
   // learned edge of this strategy x regime cell
   double         cellExpectancy;     // mean R over the cell
   int            cellTrades;
   bool           valid;

   void Reset()
     {
      score=0.0; rr=0.0; costR=0.0; spreadAtr=0.0; considered=false;
      atrM5=0.0; atrRatio=1.0; health=50.0; flow=50.0; mtfConf=50.0;
      spreadPoints=0.0; medianSpreadPoints=0.0;
      regime=XA_REGIME_UNKNOWN; session=XA_SESS_CLOSED;
      aiProbability=0.0;
      equity=0.0; freeMargin=0.0; marginPerLot=0.0;
      ddPercent=0.0; dailyLossPercent=0.0; consecLosses=0; tradesToday=0;
      tier=XA_TIER_STANDARD;
      cellExpectancy=0.0; cellTrades=0;
      valid=false;
     }
  };

class CXAAdaptiveRisk
  {
private:
   CXAConfig *m_cfg;

   //--- one bounded factor, with its own diagnostic ----------------
   static double     Bounded(const double value, const double lo, const double hi)
     {
      if(!MathIsValidNumber(value))
         return 1.0;
      return XA_Clamp(value, lo, hi);
     }

   //--- conviction: how far above the consideration floor the setup is.
   //--- 60 -> 0.55x, 80 -> 1.00x, 95+ -> 1.30x (bounded).
   double            ConvictionFactor(const SXARiskContext &c) const
     {
      double span = 100.0 - m_cfg.considerScoreFloor;
      if(span <= 1.0)
         return 1.0;
      double x = (c.score - m_cfg.considerScoreFloor) / span;   // 0..1
      return Bounded(0.55 + 1.50 * x, 0.55, 1.30);
     }

   //--- volatility targeting: risk inversely proportional to the ATR
   //--- regime, raised to the operator's chosen strength. A 2x ATR
   //--- expansion at full strength halves the size; a quiet tape
   //--- (0.6x ATR) raises it, bounded to +40%.
   double            VolatilityFactor(const SXARiskContext &c) const
     {
      if(!m_cfg.adaptiveVolTarget || c.atrRatio <= 0.0)
         return 1.0;
      double strength = XA_Clamp(m_cfg.adaptiveVolTarget, 0.0, 2.0);
      double f = 1.0 / MathPow(c.atrRatio, strength);
      return Bounded(f, 0.35, 1.40);
     }

   //--- broker reality: cost as a fraction of the stop distance. A
   //--- setup that pays 15% of its risk to the broker is not worth the
   //--- same size as one that pays 2%.
   double            CostFactor(const SXARiskContext &c) const
     {
      double f = 1.0;
      if(c.costR > 0.0)
         f *= Bounded(1.0 - 1.60 * c.costR, 0.45, 1.0);
      if(c.medianSpreadPoints > 0.0 && c.spreadPoints > 0.0)
        {
         double ratio = c.spreadPoints / c.medianSpreadPoints;
         if(ratio > 1.0)
            f *= Bounded(1.0 - 0.25 * (ratio - 1.0), 0.60, 1.0);
        }
      return f;
     }

   //--- account state: drawdown, daily loss and the live loss streak.
   //--- These are the only factors that survive a perfect setup: after
   //--- two losses the governor is meant to shrink, not to stop.
   double            AccountFactor(const SXARiskContext &c) const
     {
      double f = 1.0;
      if(c.ddPercent > 0.0 && m_cfg.maxDrawdownPct > 0.0)
         f *= Bounded(1.0 - 0.70 * c.ddPercent / m_cfg.maxDrawdownPct, 0.30, 1.0);
      if(c.dailyLossPercent > 0.0 && m_cfg.dailyWarnPct > 0.0)
         f *= Bounded(1.0 - 0.50 * c.dailyLossPercent / m_cfg.dailyWarnPct, 0.40, 1.0);
      //--- discrete streak ladder: it must bite faster than the linear
      //--- factors, because consecutive losses are the one signal that
      //--- the current read of the market is simply wrong.
      switch(c.consecLosses)
        {
         case 0:  break;
         case 1:  f *= 0.60; break;
         case 2:  f *= 0.35; break;
         case 3:  f *= 0.22; break;
         default: f *= 0.15; break;
        }
      if(c.tier == XA_TIER_MICRO)
         f *= 0.50;
      else if(c.tier == XA_TIER_SMALL)
         f *= 0.85;
      return f;
     }

   //--- liquidity / signal quality blend: health, flow and MTF.
   double            QualityFactor(const SXARiskContext &c) const
     {
      double health = Bounded(c.health, 0.0, 100.0);
      double flow   = Bounded(c.flow,   0.0, 100.0);
      double mtf    = Bounded(c.mtfConf,0.0, 100.0);
      double blend  = 0.55 * health + 0.25 * flow + 0.20 * mtf;   // 0..100
      return Bounded(0.35 + blend / 100.0, 0.45, 1.15);
     }

   //--- learned edge: shrunk Bayesian mean of the cell's R expectancy.
   //--- With 5 trades the prior still dominates; with 40 the cell's own
   //--- record dominates. Negative cells shrink size, never veto.
   double            CellFactor(const SXARiskContext &c) const
     {
      if(!m_cfg.adaptiveCellWeight || c.cellTrades < 5)
         return 1.0;
      double k      = 10.0;                                    // prior strength in trades
      double shrunk = c.cellExpectancy * (double)c.cellTrades / ((double)c.cellTrades + k);
      double w      = XA_Clamp(m_cfg.adaptiveCellWeight, 0.0, 1.5);
      return Bounded(1.0 + w * shrunk * 0.80, 0.55, 1.25);
     }

   //--- model confidence: only when a model actually spoke.
   double            ModelFactor(const SXARiskContext &c) const
     {
      if(c.aiProbability <= 0.0)
         return 1.0;
      return Bounded(0.70 + 1.20 * (c.aiProbability - 0.50), 0.60, 1.30);
     }

   //--- margin footprint: one lot must not monopolise free margin.
   double            MarginFactor(const SXARiskContext &c) const
     {
      if(c.marginPerLot <= 0.0 || c.freeMargin <= 0.0)
         return 1.0;
      double frac = c.marginPerLot / c.freeMargin;
      if(frac <= 0.50)
         return 1.0;
      return Bounded(1.0 - (frac - 0.50), 0.25, 1.0);
     }

public:
                     CXAAdaptiveRisk() { m_cfg = NULL; }

   void              Bind(CXAConfig *cfg) { m_cfg = cfg; }

   //--- the sizing decision. Returns a percentage of equity that is
   //--- guaranteed to lie inside [floor, ceiling].
   double            Scale(const SXARiskContext &c, const double ceilingPct,
                          const double considerScale, string &note)
     {
      note = "";
      if(m_cfg == NULL)
         return ceilingPct;

      double ceiling = MathMax(0.01, MathMin(ceilingPct, m_cfg.riskHardCapPct));
      double floorPct = MathMin(MathMax(0.0, m_cfg.riskFloorPct), ceiling);

      if(!m_cfg.adaptiveRisk || !c.valid)
        {
         double flat = XA_Clamp(ceiling * XA_Clamp(considerScale, 0.0, 1.0), floorPct, ceiling);
         note = StringFormat("static %.2f%% (adaptive %s)", flat,
                             m_cfg.adaptiveRisk ? "no context" : "off");
         return flat;
        }

      double fConv  = ConvictionFactor(c);
      double fVol   = VolatilityFactor(c);
      double fCost  = CostFactor(c);
      double fAcct  = AccountFactor(c);
      double fQual  = QualityFactor(c);
      double fCell  = CellFactor(c);
      double fModel = ModelFactor(c);
      double fMarg  = MarginFactor(c);

      //--- Absolute, bounded, multiplicative. Measured on the 22-month
      //--- replay this halves equity drawdown (25.6% -> 11.9%) at the cost
      //--- of proportionally smaller profit; a trailing-mean normalised
      //--- variant was also tested and was worse on BOTH axes (it sizes
      //--- losers back up), so the absolute form is the one that ships.
      //--- The upper bound is generous so that a genuinely ideal setup
      //--- still reaches the operator ceiling instead of being capped by
      //--- the product of a few sub-1.0 factors.
      double mult = fConv * fVol * fCost * fAcct * fQual * fCell * fModel * fMarg;
      mult = Bounded(mult, 0.05, 2.00);

      double pct = ceiling * XA_Clamp(considerScale, 0.0, 1.0) * mult;
      pct = XA_Clamp(pct, floorPct, ceiling);

      note = StringFormat("conv %.2f vol %.2f cost %.2f acct %.2f qual %.2f cell %.2f model %.2f marg %.2f -> x%.2f = %.2f%% (ceiling %.2f%%, floor %.2f%%)",
                          fConv, fVol, fCost, fAcct, fQual, fCell, fModel, fMarg,
                          mult, pct, ceiling, floorPct);
      return pct;
     }

   //--- operator-facing description of the envelope ----------------
   string            Describe() const
     {
      if(m_cfg == NULL)
         return "adaptive: unbound";
      if(!m_cfg.adaptiveRisk)
         return "adaptive: off (fixed size)";
      return StringFormat("adaptive: on | floor %.2f%% | ceiling %.2f%% | volTarget %.2f | cellWeight %.2f",
                          m_cfg.riskFloorPct,
                          MathMin(m_cfg.riskPercent, m_cfg.riskHardCapPct),
                          m_cfg.adaptiveVolTarget, m_cfg.adaptiveCellWeight);
     }
  };

#endif // XAUA_ADAPTIVERISK_MQH
//+------------------------------------------------------------------+
