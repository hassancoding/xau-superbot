//+------------------------------------------------------------------+
//|                                                    Arbiter.mqh   |
//|  L5 - one position at a time by default. Picks the candidate     |
//|  with the highest expected R after costs. A tie means no trade.  |
//+------------------------------------------------------------------+
#ifndef XAUA_ARBITER_MQH
#define XAUA_ARBITER_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"

class CXAArbiter
  {
public:
   //--- expected R proxy ------------------------------------------
   // With no validated model, probability is a conservative function
   // of the composite score. With a model, the calibrated probability
   // replaces it. Never treat this as a promise of profitability.
   double            ExpectedR(const SXASetup &s) const
     {
      if(!s.valid)
         return -999.0;
      double p = s.aiProbability;
      if(p <= 0.0)
         p = 0.35 + 0.40 * XA_Clamp(s.score / 100.0, 0.0, 1.0);
      p = XA_Clamp(p, 0.01, 0.99);
      double win  = MathAbs(s.tp1 - s.entry);
      double loss = MathAbs(s.entry - s.stop);
      if(loss <= 0.0)
         return -999.0;
      double rr = win / loss;
      double costR = s.costR;
      return p * (rr - costR) - (1.0 - p) * (1.0 + costR);
     }

   //--- select the best candidate; ties are refused --------------
   bool              Select(SXASetup &list[], const int count, SXASetup &best,
                            ENUM_XA_REJECT &why)
     {
      why = XA_REJ_NONE;
      best.Reset();
      if(count <= 0)
        {
         why = XA_REJ_NONE;
         return false;
        }

      double bestScore = -1e9;
      int    bestIdx = -1;
      bool   tie = false;

      for(int i = 0; i < count; i++)
        {
         if(!list[i].valid)
            continue;
         double er = ExpectedR(list[i]);
         if(er > bestScore + 1e-9)
           {
            bestScore = er;
            bestIdx = i;
            tie = false;
           }
         else
            if(MathAbs(er - bestScore) <= 1e-9)
               tie = true;
        }

      if(bestIdx < 0)
        {
         why = XA_REJ_STRATEGY_INVALID;
         return false;
        }
      if(tie)
        {
         why = XA_REJ_ARBITER_TIE;
         return false;
        }

      best = list[bestIdx];
      return true;
     }
  };

#endif // XAUA_ARBITER_MQH
//+------------------------------------------------------------------+
