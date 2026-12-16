//+------------------------------------------------------------------+
//|                                              StructureEngine.mqh |
//|  L3 support - deterministic SMC vocabulary (blueprint 5.1).      |
//|  Definitions are testable code, not discretion:                 |
//|   swing = symmetric fractal confirmed N bars later               |
//|   BOS   = close beyond a confirmed swing (wicks do not count)    |
//|   MSS   = after a sweep, close beyond the first opposing minor   |
//|           swing that formed after the sweep bar                  |
//|   sweep = wick beyond a level, close back inside, ATR-filtered   |
//|   FVG / OB / premium-discount = EXPERIMENTAL features only       |
//+------------------------------------------------------------------+
#ifndef XAUA_STRUCTUREENGINE_MQH
#define XAUA_STRUCTUREENGINE_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"

struct SXASwingPoint
  {
   double   price;
   datetime time;
   int      bar;        // series index (0 = newest)
   bool     isHigh;
   bool     confirmed;
  };

struct SXALiquidityLevel
  {
   double   price;
   int      kind;       // 1 PDH, 2 PDL, 3 swing high, 4 swing low, 5 eq high, 6 eq low,
                        // 7 round number, 8 session high, 9 session low
   double   strength;   // 0..1 hypothesis-based score
   datetime time;
   string   label;
  };

class CXAStructureEngine
  {
private:
   string            m_symbol;
   CXAConfig        *m_cfg;
   ENUM_TIMEFRAMES   m_tf;
   int               m_fractal;
   int               m_bars;
   double            m_atr;
   SXASwingPoint     m_highs[];
   SXASwingPoint     m_lows[];
   SXALiquidityLevel m_levels[];
   double            m_pdHigh;
   double            m_pdLow;
   double            m_sessionHigh;
   double            m_sessionLow;
   datetime          m_lastUpdate;

   ENUM_TIMEFRAMES   Frame() const { return (m_tf == PERIOD_CURRENT) ? PERIOD_M5 : m_tf; }

   void              AddHigh(const double price, const datetime t, const int bar)
     {
      int n = ArraySize(m_highs);
      ArrayResize(m_highs, n + 1);
      m_highs[n].price = price;
      m_highs[n].time = t;
      m_highs[n].bar = bar;
      m_highs[n].isHigh = true;
      m_highs[n].confirmed = (bar >= m_fractal);
     }

   void              AddLow(const double price, const datetime t, const int bar)
     {
      int n = ArraySize(m_lows);
      ArrayResize(m_lows, n + 1);
      m_lows[n].price = price;
      m_lows[n].time = t;
      m_lows[n].bar = bar;
      m_lows[n].isHigh = false;
      m_lows[n].confirmed = (bar >= m_fractal);
     }

public:
                     CXAStructureEngine()
     {
      m_symbol = "";
      m_cfg = NULL;
      m_tf = PERIOD_M5;
      m_fractal = 2;
      m_bars = 200;
      m_atr = 0.0;
      m_pdHigh = 0.0;
      m_pdLow = 0.0;
      m_sessionHigh = 0.0;
      m_sessionLow = 0.0;
      m_lastUpdate = 0;
     }

   void              Bind(CXAConfig *cfg, const string symbol, const ENUM_TIMEFRAMES tf, const int fractal = 2)
     {
      m_cfg = cfg;
      m_symbol = symbol;
      m_tf = tf;
      m_fractal = (fractal < 1) ? 1 : fractal;
     }

   double            Atr() const { return m_atr; }
   datetime          LastUpdate() const { return m_lastUpdate; }
   int               HighCount() const { return ArraySize(m_highs); }
   int               LowCount()  const { return ArraySize(m_lows); }

   //--- rebuild swings and liquidity -------------------------------
   bool              Update(const int bars = 200)
     {
      m_bars = (bars < 50) ? 50 : bars;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      int copied = CopyRates(m_symbol, Frame(), 0, m_bars, r);
      if(copied < m_bars / 2)
         return false;

      m_atr = XA_ATR(m_symbol, Frame(), 14, 1);

      ArrayResize(m_highs, 0);
      ArrayResize(m_lows, 0);

      int limit = copied - m_fractal - 1;
      for(int i = m_fractal; i <= limit; i++)
        {
         bool isHigh = true;
         bool isLow  = true;
         for(int k = 1; k <= m_fractal; k++)
           {
            if(r[i].high <= r[i - k].high || r[i].high < r[i + k].high)
               isHigh = false;
            if(r[i].low >= r[i - k].low || r[i].low > r[i + k].low)
               isLow = false;
            if(!isHigh && !isLow)
               break;
           }
         if(isHigh)
            AddHigh(r[i].high, r[i].time, i);
         if(isLow)
            AddLow(r[i].low, r[i].time, i);
        }

      // previous day extremes (D1 bars, index 1 = yesterday)
      MqlRates d[];
      ArraySetAsSeries(d, true);
      if(CopyRates(m_symbol, PERIOD_D1, 0, 3, d) >= 2)
        {
         m_pdHigh = d[1].high;
         m_pdLow  = d[1].low;
        }

      BuildLiquidity();
      m_lastUpdate = TimeCurrent();
      return true;
     }

   //--- swing accessors -------------------------------------------
   double            LastSwingHigh(const int back = 0) const
     {
      int n = ArraySize(m_highs);
      int idx = n - 1 - back;
      if(idx < 0)
         return 0.0;
      return m_highs[idx].price;
     }

   double            LastSwingLow(const int back = 0) const
     {
      int n = ArraySize(m_lows);
      int idx = n - 1 - back;
      if(idx < 0)
         return 0.0;
      return m_lows[idx].price;
     }

   int               LastSwingHighBar(const int back = 0) const
     {
      int n = ArraySize(m_highs);
      int idx = n - 1 - back;
      if(idx < 0)
         return -1;
      return m_highs[idx].bar;
     }

   int               LastSwingLowBar(const int back = 0) const
     {
      int n = ArraySize(m_lows);
      int idx = n - 1 - back;
      if(idx < 0)
         return -1;
      return m_lows[idx].bar;
     }

   //--- full swing record (used by the visual layer to anchor trend lines
   //--- on the same pivots the strategies trade, not on a second detector)
   bool              SwingHighAt(const int back, SXASwingPoint &out) const
     {
      int n = ArraySize(m_highs);
      int idx = n - 1 - back;
      if(idx < 0)
         return false;
      out = m_highs[idx];
      return true;
     }

   bool              SwingLowAt(const int back, SXASwingPoint &out) const
     {
      int n = ArraySize(m_lows);
      int idx = n - 1 - back;
      if(idx < 0)
         return false;
      out = m_lows[idx];
      return true;
     }

   //--- structural bias from the last two swing pairs -------------
   ENUM_XA_DIR       Bias() const
     {
      if(ArraySize(m_highs) < 2 || ArraySize(m_lows) < 2)
         return XA_DIR_NONE;
      double h1 = LastSwingHigh(0), h2 = LastSwingHigh(1);
      double l1 = LastSwingLow(0),  l2 = LastSwingLow(1);
      if(h1 > h2 && l1 > l2)
         return XA_DIR_BUY;
      if(h1 < h2 && l1 < l2)
         return XA_DIR_SELL;
      return XA_DIR_NONE;
     }

   //--- BOS: close beyond the last confirmed swing ----------------
   bool              BOS(const ENUM_XA_DIR dir, double &level, int &barsAgo)
     {
      level = 0.0;
      barsAgo = -1;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, Frame(), 0, 12, r) < 5)
         return false;

      double swing = (dir == XA_DIR_BUY) ? LastSwingHigh(0) : LastSwingLow(0);
      if(swing <= 0.0)
         return false;

      for(int i = 1; i <= 4; i++)
        {
         bool broken = (dir == XA_DIR_BUY) ? (r[i].close > swing) : (r[i].close < swing);
         if(broken)
           {
            level = swing;
            barsAgo = i;
            return true;
           }
        }
      return false;
     }

   //--- MSS: after a sweep, close beyond the first opposing minor
   //--- swing that formed after the sweep bar ---------------------
   bool              MSS(const ENUM_XA_DIR dir, const int sweepBar, double &level)
     {
      level = 0.0;
      if(sweepBar < 0)
         return false;

      // first opposing minor swing formed after (newer than) the sweep
      int bestBar = -1;
      double bestPrice = 0.0;
      int n = (dir == XA_DIR_BUY) ? ArraySize(m_highs) : ArraySize(m_lows);
      if(n <= 0)
         return false;

      for(int i = n - 1; i >= 0; i--)   // newest first among stored swings
        {
         int bar = (dir == XA_DIR_BUY) ? m_highs[i].bar : m_lows[i].bar;
         double price = (dir == XA_DIR_BUY) ? m_highs[i].price : m_lows[i].price;
         if(bar < 0 || bar >= sweepBar)
            continue;             // not formed after the sweep
         if(!(dir == XA_DIR_BUY ? m_highs[i].confirmed : m_lows[i].confirmed))
            continue;
         if(bestBar < 0 || bar > bestBar) // nearest to the sweep
           {
            bestBar = bar;
            bestPrice = price;
           }
        }
      if(bestBar < 0 || bestPrice <= 0.0)
         return false;

      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, Frame(), 0, MathMax(bestBar + 3, 8), r) < bestBar + 2)
         return false;

      for(int i = 1; i < bestBar; i++)
        {
         bool shifted = (dir == XA_DIR_BUY) ? (r[i].close > bestPrice) : (r[i].close < bestPrice);
         if(shifted)
           {
            level = bestPrice;
            return true;
           }
        }
      return false;
     }

   //--- sweep: wick beyond a level, close back inside, ATR-filtered
   bool              Sweep(const ENUM_XA_DIR dir, double &level, int &sweepBar, double &depthAtr)
     {
      level = 0.0;
      sweepBar = -1;
      depthAtr = 0.0;
      if(m_atr <= 0.0)
         return false;

      MqlRates r[];
      ArraySetAsSeries(r, true);
      int lookback = 8;
      if(m_cfg != NULL)
        {
         lookback = m_cfg.sweepLookbackBars;
         if(lookback < 4)
            lookback = 4;
        }
      if(CopyRates(m_symbol, Frame(), 0, lookback + 8, r) < lookback + 2)
         return false;

      for(int i = 1; i <= lookback; i++)
        {
         double ref = 0.0;
         if(dir == XA_DIR_BUY)
           {
            // sweep of a low: nearest swing low older than bar i
            for(int k = 0; k < ArraySize(m_lows); k++)
              {
               if(m_lows[k].bar <= i)
                  continue;
               ref = m_lows[k].price;
               break;
              }
            if(ref <= 0.0)
               continue;
            bool swept = (r[i].low < ref) && (r[i].close > ref);
            double depth = (ref - r[i].low) / m_atr;
            if(swept && depth >= 0.02 && depth <= 0.9)
              {
               level = ref;
               sweepBar = i;
               depthAtr = depth;
               return true;
              }
           }
         else
           {
            for(int k = 0; k < ArraySize(m_highs); k++)
              {
               if(m_highs[k].bar <= i)
                  continue;
               ref = m_highs[k].price;
               break;
              }
            if(ref <= 0.0)
               continue;
            bool swept = (r[i].high > ref) && (r[i].close < ref);
            double depth = (r[i].high - ref) / m_atr;
            if(swept && depth >= 0.02 && depth <= 0.9)
              {
               level = ref;
               sweepBar = i;
               depthAtr = depth;
               return true;
              }
           }
        }
      return false;
     }

   //--- displacement: impulsive body + range ----------------------
   bool              Displacement(ENUM_XA_DIR &dir, double &bodyRatio, double &rangeAtr)
     {
      dir = XA_DIR_NONE;
      bodyRatio = 0.0;
      rangeAtr = 0.0;
      if(m_atr <= 0.0)
         return false;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, Frame(), 0, 6, r) < 4)
         return false;

      for(int i = 1; i <= 2; i++)
        {
         double body = MathAbs(r[i].close - r[i].open);
         double range = r[i].high - r[i].low;
         if(range <= 0.0)
            continue;
         double br = body / range;
         double ra = range / m_atr;
         bool up = (r[i].close > r[i].open);
         if(br >= 0.55 && ra >= 0.8)
           {
            dir = up ? XA_DIR_BUY : XA_DIR_SELL;
            bodyRatio = br;
            rangeAtr = ra;
            return true;
           }
        }
      return false;
     }

   //--- FVG (EXPERIMENTAL): three-candle imbalance -----------------
   bool              FindFVG(const ENUM_XA_DIR dir, double &top, double &bottom, int &barsAgo)
     {
      top = 0.0;
      bottom = 0.0;
      barsAgo = -1;
      if(m_atr <= 0.0)
         return false;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, Frame(), 0, 25, r) < 10)
         return false;

      for(int i = 1; i <= 12; i++)
        {
         if(i + 2 >= ArraySize(r))
            break;
         if(dir == XA_DIR_BUY)
           {
            double gapTop = r[i].low;
            double gapBottom = r[i + 2].high;
            if(gapTop > gapBottom && (gapTop - gapBottom) >= 0.15 * m_atr)
              {
               top = gapTop;
               bottom = gapBottom;
               barsAgo = i;
               return true;
              }
           }
         else
           {
            double gapTop = r[i + 2].low;
            double gapBottom = r[i].high;
            if(gapBottom > gapTop && (gapBottom - gapTop) >= 0.15 * m_atr)
              {
               top = gapBottom;
               bottom = gapTop;
               barsAgo = i;
               return true;
              }
           }
        }
      return false;
     }

   //--- order block (EXPERIMENTAL): last opposite candle before the
   //--- structure-breaking displacement bar -----------------------
   bool              OrderBlock(const ENUM_XA_DIR dir, double &top, double &bottom)
     {
      top = 0.0;
      bottom = 0.0;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, Frame(), 0, 15, r) < 8)
         return false;

      for(int i = 2; i <= 6; i++)
        {
         bool impulseUp = (r[i].close > r[i].open);
         if(dir == XA_DIR_BUY && impulseUp)
           {
            // walk forward to find the last down candle before the impulse
            for(int k = i + 1; k <= i + 3 && k < ArraySize(r); k++)
              {
               if(r[k].close < r[k].open)
                 {
                  top = r[k].high;
                  bottom = r[k].low;
                  return true;
                 }
              }
           }
         if(dir == XA_DIR_SELL && !impulseUp)
           {
            for(int k = i + 1; k <= i + 3 && k < ArraySize(r); k++)
              {
               if(r[k].close > r[k].open)
                 {
                  top = r[k].high;
                  bottom = r[k].low;
                  return true;
                 }
              }
           }
        }
      return false;
     }

   //--- premium / discount inside the active dealing range --------
   bool              PremiumDiscount(ENUM_XA_DIR &zone, double &position)
     {
      zone = XA_DIR_NONE;
      position = 0.5;
      double hi = LastSwingHigh(0);
      double lo = LastSwingLow(0);
      if(hi <= 0.0 || lo <= 0.0 || hi <= lo)
         return false;

      double price = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(price <= 0.0)
         return false;

      position = XA_Clamp((price - lo) / (hi - lo), 0.0, 1.0);
      if(position > 0.5)
         zone = XA_DIR_SELL;   // premium: favourable for shorts
      else
         zone = XA_DIR_BUY;    // discount: favourable for longs
      return true;
     }

   //--- round-number grid feature (Osler: stops cluster just beyond)
   double            RoundNumberStep() const
     {
      double price = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(price >= 1000.0)
         return 10.0;
      if(price >= 100.0)
         return 1.0;
      return 0.1;
     }

   double            NearestRoundNumber(const double price)
     {
      double step = RoundNumberStep();
      if(step <= 0.0)
         return price;
      return MathRound(price / step) * step;
     }

   double            RoundNumberDistanceAtr(const double price)
     {
      if(m_atr <= 0.0)
         return 999.0;
      double rn = NearestRoundNumber(price);
      return MathAbs(price - rn) / m_atr;
     }

   //--- equal highs / lows within an ATR-relative tolerance -------
   bool              EqualLevel(const bool highs, double &level, double &strength)
     {
      level = 0.0;
      strength = 0.0;
      if(m_atr <= 0.0)
         return false;
      double tol = 0.25 * m_atr;
      int n = highs ? ArraySize(m_highs) : ArraySize(m_lows);
      if(n < 2)
         return false;

      for(int i = n - 1; i >= 1; i--)
        {
         double p1 = highs ? m_highs[i].price : m_lows[i].price;
         for(int k = i - 1; k >= 0 && k >= i - 6; k--)
           {
            double p2 = highs ? m_highs[k].price : m_lows[k].price;
            if(MathAbs(p1 - p2) <= tol && MathAbs(p1 - p2) > 0.0)
              {
               level = (p1 + p2) * 0.5;
               strength = 1.0 - (MathAbs(p1 - p2) / tol) * 0.5;
               return true;
              }
           }
        }
      return false;
     }

   //--- liquidity map ---------------------------------------------
   void              BuildLiquidity()
     {
      ArrayResize(m_levels, 0);
      double atr = (m_atr > 0.0) ? m_atr : XA_ATR(m_symbol, Frame(), 14, 1);
      if(atr <= 0.0)
         return;

      double price = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(price <= 0.0)
         return;

      // previous day extremes
      if(m_pdHigh > 0.0)
        {
         int n = ArraySize(m_levels);
         ArrayResize(m_levels, n + 1);
         m_levels[n].price = m_pdHigh;
         m_levels[n].kind = 1;
         m_levels[n].strength = 0.9;
         m_levels[n].time = 0;
         m_levels[n].label = "PDH";
        }
      if(m_pdLow > 0.0)
        {
         int n = ArraySize(m_levels);
         ArrayResize(m_levels, n + 1);
         m_levels[n].price = m_pdLow;
         m_levels[n].kind = 2;
         m_levels[n].strength = 0.9;
         m_levels[n].time = 0;
         m_levels[n].label = "PDL";
        }

      // session extremes (today)
      MqlRates h[];
      ArraySetAsSeries(h, true);
      if(CopyRates(m_symbol, PERIOD_H1, 0, 24, h) > 3)
        {
         double sh = h[1].high, sl = h[1].low;
         for(int i = 2; i < 24 && i < ArraySize(h); i++)
           {
            sh = MathMax(sh, h[i].high);
            sl = MathMin(sl, h[i].low);
           }
         int n = ArraySize(m_levels);
         ArrayResize(m_levels, n + 2);
         m_levels[n].price = sh;   m_levels[n].kind = 8; m_levels[n].strength = 0.5;
         m_levels[n].time = h[1].time; m_levels[n].label = "SESSION_HIGH";
         m_levels[n + 1].price = sl; m_levels[n + 1].kind = 9; m_levels[n + 1].strength = 0.5;
         m_levels[n + 1].time = h[1].time; m_levels[n + 1].label = "SESSION_LOW";
        }

      // recent swing extremes within 6 ATR of price
      for(int i = ArraySize(m_highs) - 1; i >= 0; i--)
        {
         if(!m_highs[i].confirmed)
            continue;
         if(MathAbs(m_highs[i].price - price) > 6.0 * atr)
            continue;
         int n = ArraySize(m_levels);
         ArrayResize(m_levels, n + 1);
         m_levels[n].price = m_highs[i].price;
         m_levels[n].kind = 3;
         m_levels[n].strength = 0.4;
         m_levels[n].time = m_highs[i].time;
         m_levels[n].label = "SWING_HIGH";
         if(n > 12)
            break;
        }
      for(int i = ArraySize(m_lows) - 1; i >= 0; i--)
        {
         if(!m_lows[i].confirmed)
            continue;
         if(MathAbs(m_lows[i].price - price) > 6.0 * atr)
            continue;
         int n = ArraySize(m_levels);
         ArrayResize(m_levels, n + 1);
         m_levels[n].price = m_lows[i].price;
         m_levels[n].kind = 4;
         m_levels[n].strength = 0.4;
         m_levels[n].time = m_lows[i].time;
         m_levels[n].label = "SWING_LOW";
         if(n > 24)
            break;
        }

      // equal highs / lows
      double eqPrice = 0.0, eqStrength = 0.0;
      if(EqualLevel(true, eqPrice, eqStrength))
        {
         int n = ArraySize(m_levels);
         ArrayResize(m_levels, n + 1);
         m_levels[n].price = eqPrice; m_levels[n].kind = 5;
         m_levels[n].strength = eqStrength; m_levels[n].time = 0; m_levels[n].label = "EQUAL_HIGHS";
        }
      if(EqualLevel(false, eqPrice, eqStrength))
        {
         int n = ArraySize(m_levels);
         ArrayResize(m_levels, n + 1);
         m_levels[n].price = eqPrice; m_levels[n].kind = 6;
         m_levels[n].strength = eqStrength; m_levels[n].time = 0; m_levels[n].label = "EQUAL_LOWS";
        }

      // round numbers within 4 ATR
      double step = RoundNumberStep();
      double base = MathRound(price / step) * step;
      for(int k = -4; k <= 4; k++)
        {
         double lvl = base + (double)k * step;
         if(lvl <= 0.0 || MathAbs(lvl - price) > 4.0 * atr)
            continue;
         int n = ArraySize(m_levels);
         ArrayResize(m_levels, n + 1);
         m_levels[n].price = lvl; m_levels[n].kind = 7;
         m_levels[n].strength = (MathAbs(lvl - price) < atr * 0.5) ? 0.35 : 0.25;
         m_levels[n].time = 0;
         m_levels[n].label = "ROUND";
        }
     }

   int               LiquidityCount() const { return ArraySize(m_levels); }

   bool              LiquidityAt(const int index, SXALiquidityLevel &out) const
     {
      if(index < 0 || index >= ArraySize(m_levels))
         return false;
      out = m_levels[index];
      return true;
     }

   //--- nearest opposing liquidity in direction of travel ---------
   bool              NearestOpposingLiquidity(const ENUM_XA_DIR dir, const double fromPrice,
                                              const int nth, double &level, double &strength)
     {
      level = 0.0;
      strength = 0.0;
      double spread = XA_Spread(m_symbol);

      double dists[];
      double prices[];
      double strengths[];
      ArrayResize(dists, 0);
      ArrayResize(prices, 0);
      ArrayResize(strengths, 0);

      for(int i = 0; i < ArraySize(m_levels); i++)
        {
         double p = m_levels[i].price;
         if(dir == XA_DIR_BUY && p <= fromPrice + spread)
            continue;
         if(dir == XA_DIR_SELL && p >= fromPrice - spread)
            continue;
         int n = ArraySize(dists);
         ArrayResize(dists, n + 1);
         ArrayResize(prices, n + 1);
         ArrayResize(strengths, n + 1);
         dists[n] = MathAbs(p - fromPrice);
         prices[n] = p;
         strengths[n] = m_levels[i].strength;
        }

      int n = ArraySize(dists);
      if(n == 0)
         return false;

      for(int a = 0; a < n - 1; a++)
         for(int b = a + 1; b < n; b++)
            if(dists[b] < dists[a])
              {
               double td = dists[a];     dists[a] = dists[b];     dists[b] = td;
               double tp = prices[a];    prices[a] = prices[b];   prices[b] = tp;
               double ts = strengths[a]; strengths[a] = strengths[b]; strengths[b] = ts;
              }

      int idx = (nth < n) ? nth : n - 1;
      if(idx < 0)
         return false;
      level = prices[idx];
      strength = strengths[idx];
      return true;
     }

   //--- structural stop: beyond the newest opposing swing ---------
   double            StructureStop(const ENUM_XA_DIR dir, const double bufferAtr)
     {
      double buf = bufferAtr * ((m_atr > 0.0) ? m_atr : XA_ATR(m_symbol, Frame(), 14, 1));
      if(dir == XA_DIR_BUY)
        {
         double sw = LastSwingLow(0);
         if(sw <= 0.0)
            return 0.0;
         return sw - buf;
        }
      double sh = LastSwingHigh(0);
      if(sh <= 0.0)
         return 0.0;
      return sh + buf;
     }

   //--- previous day high/low getters ----------------------------
   double            PrevDayHigh() const { return m_pdHigh; }
   double            PrevDayLow()  const { return m_pdLow; }

   //--- range detection for S4 -----------------------------------
   bool              RangeBound(double &hi, double &lo, double &widthAtr)
     {
      hi = 0.0;
      lo = 0.0;
      widthAtr = 0.0;
      if(m_atr <= 0.0)
         return false;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(m_symbol, PERIOD_M5, 0, 40, r) < 30)
         return false;

      hi = r[1].high;
      lo = r[1].low;
      for(int i = 2; i <= 30; i++)
        {
         hi = MathMax(hi, r[i].high);
         lo = MathMin(lo, r[i].low);
        }
      widthAtr = (hi - lo) / m_atr;
      // a range is a narrow box with price in its interior third
      if(widthAtr > 8.0)
         return false;
      double price = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double pos = XA_SafeDiv(price - lo, hi - lo, 0.5);
      if(pos > 0.33 && pos < 0.67)
         return false;
      return true;
     }
  };

#endif // XAUA_STRUCTUREENGINE_MQH
//+------------------------------------------------------------------+
