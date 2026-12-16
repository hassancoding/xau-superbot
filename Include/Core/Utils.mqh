//+------------------------------------------------------------------+
//|                                                        Utils.mqh |
//|  Numeric helpers. Every function is symbol-aware: no hard-coded  |
//|  digits, pip size, tick size or volume step anywhere.            |
//+------------------------------------------------------------------+
#ifndef XAUA_UTILS_MQH
#define XAUA_UTILS_MQH

//--- safe division -------------------------------------------------
double XA_SafeDiv(const double numerator, const double denominator, const double fallback = 0.0)
  {
   if(denominator == 0.0 || !MathIsValidNumber(denominator) || !MathIsValidNumber(numerator))
      return fallback;
   return numerator / denominator;
  }

//--- clamp ---------------------------------------------------------
double XA_Clamp(const double v, const double lo, const double hi)
  {
   if(!MathIsValidNumber(v))
      return lo;
   if(v < lo) return lo;
   if(v > hi) return hi;
   return v;
  }

//--- scale 0..100 from a ratio window ------------------------------
double XA_ScaleTo100(const double value, const double lo, const double hi)
  {
   if(hi <= lo)
      return 0.0;
   return XA_Clamp(100.0 * (value - lo) / (hi - lo), 0.0, 100.0);
  }

//--- point size ----------------------------------------------------
double XA_Point(const string symbol)
  {
   double p = SymbolInfoDouble(symbol, SYMBOL_POINT);
   return (p > 0.0) ? p : 0.00001;
  }

//--- tick size -----------------------------------------------------
double XA_TickSize(const string symbol)
  {
   double t = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   if(t > 0.0)
      return t;
   double p = XA_Point(symbol);
   return p;
  }

//--- price normalised to the symbol tick grid ----------------------
double XA_NormPrice(const string symbol, const double price)
  {
   double tick = XA_TickSize(symbol);
   if(tick <= 0.0)
      return price;
   double steps = MathRound(price / tick);
   return steps * tick;
  }

//--- current spread in price units ---------------------------------
double XA_Spread(const string symbol)
  {
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   double sp  = ask - bid;
   return (sp > 0.0) ? sp : 0.0;
  }

//--- spread in points ----------------------------------------------
double XA_SpreadPoints(const string symbol)
  {
   double p = XA_Point(symbol);
   return XA_SafeDiv(XA_Spread(symbol), p, 0.0);
  }

//--- volume normalised DOWN to the step (never increases risk) -----
double XA_NormVolumeDown(const string symbol, const double volume)
  {
   double vmin = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double vstp = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(vstp <= 0.0)
      vstp = 0.01;
   if(volume <= 0.0)
      return 0.0;
   double steps = MathFloor(volume / vstp + 1e-8);
   double v = steps * vstp;
   if(vmax > 0.0 && v > vmax)
     {
      v = MathFloor(vmax / vstp + 1e-8) * vstp;
     }
   if(v < vmin)
      return 0.0;
   return v;
  }

//--- true range average (Wilder-less simple mean) ------------------
// shift 0 = current (possibly forming) bar
double XA_ATR(const string symbol, const ENUM_TIMEFRAMES tf, const int period, const int shift = 1)
  {
   if(period <= 0)
      return 0.0;
   int need = shift + period + 2;
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int copied = CopyRates(symbol, tf, 0, need, r);
   if(copied < shift + period + 1)
      return 0.0;

   double sum = 0.0;
   int    cnt = 0;
   for(int i = shift; i < shift + period && i < copied - 1; i++)
     {
      double prevClose = r[i + 1].close;
      double tr = MathMax(r[i].high, prevClose) - MathMin(r[i].low, prevClose);
      if(tr > 0.0 && MathIsValidNumber(tr))
        {
         sum += tr;
         cnt++;
        }
     }
   if(cnt == 0)
      return 0.0;
   return sum / (double)cnt;
  }

//--- frozen bars sufficiency check ---------------------------------
bool XA_HasEnoughBars(const string symbol, const ENUM_TIMEFRAMES tf, const int required)
  {
   if(required <= 0)
      return true;
   return (Bars(symbol, tf) >= required);
  }

//--- new bar detector ----------------------------------------------
bool XA_IsNewBar(const string symbol, const ENUM_TIMEFRAMES tf, datetime &lastSeen)
  {
   datetime t = (datetime)SeriesInfoInteger(symbol, tf, SERIES_LASTBAR_DATE);
   if(t == 0)
      return false;
   if(t == lastSeen)
      return false;
   bool first = (lastSeen == 0);
   lastSeen = t;
   return (!first);
  }

//--- data freshness: age of the newest tick in seconds -------------
int XA_TickAgeSeconds(const string symbol)
  {
   MqlTick t;
   if(!SymbolInfoTick(symbol, t))
      return 1000000;
   return (int)(TimeCurrent() - t.time);
  }

//--- distance in price units converted to points -------------------
double XA_PriceToPoints(const string symbol, const double distance)
  {
   double p = XA_Point(symbol);
   return XA_SafeDiv(distance, p, 0.0);
  }

//--- points to price -----------------------------------------------
double XA_PointsToPrice(const string symbol, const double points)
  {
   return points * XA_Point(symbol);
  }

//--- server time offset against GMT in seconds ---------------------
// Used by the session clock, never hard-coded.
int XA_ServerGmtOffsetSeconds()
  {
   datetime srv = TimeCurrent();
   datetime gmt = TimeGMT();
   int offset = (int)((long)srv - (long)gmt);
   return offset;
  }

//--- current UTC hour as a double (0..24) --------------------------
double XA_UtcHour()
  {
   datetime g = TimeGMT();
   MqlDateTime dt;
   TimeToStruct(g, dt);
   return (double)dt.hour + (double)dt.min / 60.0 + (double)dt.sec / 3600.0;
  }

//--- weekday of UTC time -------------------------------------------
int XA_UtcDayOfWeek()
  {
   MqlDateTime dt;
   TimeToStruct(TimeGMT(), dt);
   return dt.day_of_week;
  }

//--- round two-decimals helper for logs ----------------------------
string XA_D(const double v, const int digits = 2)
  {
   return DoubleToString(v, digits);
  }

#endif // XAUA_UTILS_MQH
//+------------------------------------------------------------------+
