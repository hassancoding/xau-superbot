//+------------------------------------------------------------------+
//|                                       S5_SessionOpeningRange.mqh |
//|  S5 Session Opening Range.                                       |
//|  Hypothesis: the initial London/NY range sets the directional    |
//|  bias once liquidity is taken on one side.                       |
//|  Failure modes: whipsaw and spread at the open - both gated.     |
//+------------------------------------------------------------------+
#ifndef XAUA_S5_OPENINGRANGE_MQH
#define XAUA_S5_OPENINGRANGE_MQH

#include "StrategyBase.mqh"

class CXAStrategyOpeningRange : public CXAStrategyBase
  {
private:
   int               m_rangeMinutes;

   //--- high/low of the first N minutes of the current session ---
   bool              SessionRange(const int minutes, double &hi, double &lo, int &bars)
     {
      hi = 0.0;
      lo = 0.0;
      bars = 0;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      int need = (minutes / 5) + 6;
      if(CopyRates(m_symbol, PERIOD_M5, 0, need, r) < 6)
         return false;

      // take the contiguous block starting from the current session bar
      int startBar = -1;
      for(int i = 1; i < ArraySize(r); i++)
        {
         MqlDateTime dt;
         TimeToStruct(r[i].time, dt);
         int hourUtc = dt.hour - (int)(XA_ServerGmtOffsetSeconds() / 3600);
         if(hourUtc < 0)
            hourUtc += 24;
         if((m_session == XA_SESS_OVERLAP || m_session == XA_SESS_NY) && hourUtc >= 12)
           {
            startBar = i;
            break;
           }
         if(m_session == XA_SESS_LONDON && hourUtc >= 7 && hourUtc < 12)
           {
            startBar = i;
            break;
           }
        }
      if(startBar < 0)
         return false;

      int maxBars = MathMin(ArraySize(r) - 1, startBar + minutes / 5);
      hi = r[startBar].high;
      lo = r[startBar].low;
      for(int i = startBar; i <= maxBars; i++)
        {
         hi = MathMax(hi, r[i].high);
         lo = MathMin(lo, r[i].low);
         bars++;
        }
      return (bars > 0);
     }

public:
                     CXAStrategyOpeningRange() { m_rangeMinutes = 30; }

   void              SetRangeMinutes(const int minutes) { m_rangeMinutes = MathMax(5, minutes); }

   virtual ENUM_XA_STRATEGY Id() const { return XA_STRAT_S5_OPENING_RANGE; }
   virtual string    Name() const { return "S5_OPENING_RANGE"; }
   virtual bool      Enabled() const { return (m_cfg != NULL && m_cfg.enableS5); }

   virtual bool      Evaluate(SXASetup &out)
     {
      out.Reset();
      out.strategy = Id();
      if(m_cfg == NULL || m_st == NULL || m_acp == NULL)
         return false;

      double atr = m_st.Atr();
      if(atr <= 0.0)
        {
         out.note = "no ATR";
         return false;
        }

      double hi = 0.0, lo = 0.0;
      int    bars = 0;
      if(!SessionRange(m_rangeMinutes, hi, lo, bars) || hi <= lo)
        {
         out.note = "opening range undefined";
         return false;
        }

      double bid = Bid();
      if(bid <= 0.0)
        {
         out.note = "no price";
         return false;
        }

      //--- liquidity taken on one side, then a close back inside ----
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M5, 0, 4, r) < 3)
         return false;

      ENUM_XA_DIR dir = XA_DIR_NONE;
      double sweptLevel = 0.0;
      bool sweptHigh = (r[1].high > hi) && (r[1].close < hi);
      bool sweptLow  = (r[1].low < lo) && (r[1].close > lo);

      if(sweptHigh)
        {
         dir = XA_DIR_SELL;
         sweptLevel = hi;
        }
      else
         if(sweptLow)
           {
            dir = XA_DIR_BUY;
            sweptLevel = lo;
           }
      if(dir == XA_DIR_NONE)
        {
         out.note = "no opening-range sweep";
         return false;
        }

      out.direction = dir;
      out.entry = MarketEntry(dir);
      out.levelPrice = sweptLevel;
      double buffer = 0.35 * atr;
      out.stop = (dir == XA_DIR_BUY) ? lo - buffer : hi + buffer;

      // target the opposite side of the opening range
      out.tp1 = (dir == XA_DIR_BUY) ? hi : lo;

      double sStruct = 75.0;
      double sLiq = 80.0;   // session extremes are high-significance liquidity
      double sMom = 55.0;
      double posInRange = XA_SafeDiv(bid - lo, hi - lo, 0.5);
      double sLoc = (dir == XA_DIR_BUY) ? (100.0 - posInRange * 100.0) : (posInRange * 100.0);

      bool ok = Finalize(out, atr, sStruct, sLiq, sMom, sLoc);
      if(!ok)
         return false;

      out.note = StringFormat("opening range %.2f-%.2f bars=%d", lo, hi, bars);
      return true;
     }
  };

#endif // XAUA_S5_OPENINGRANGE_MQH
//+------------------------------------------------------------------+
