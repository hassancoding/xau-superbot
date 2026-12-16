//+------------------------------------------------------------------+
//|                                          XAUA_ExportHistory.mq5  |
//|  Research helper - NOT a trading program.                        |
//|  Exports closed bars to CSV in MQL5\Files so the Python research  |
//|  stack (Research/) can study the same data the EA sees.          |
//|  Read-only: it never touches orders or positions.                |
//+------------------------------------------------------------------+
#property copyright "XAU AI Scalper - broker agnostic"
#property version   "1.10"
#property description "Exports bars for the XAUA research stack"
#property script_show_inputs

#include "../Include/Core/Utils.mqh"

input string           InpSymbol        = "";            // Symbol ("" = chart symbol)
input ENUM_TIMEFRAMES  InpTimeframe     = PERIOD_M5;     // Timeframe to export
input int              InpBars          = 20000;         // Bars to export (max 100000)
input ENUM_TIMEFRAMES  InpSecondTf      = PERIOD_M1;     // Optional second timeframe (PERIOD_CURRENT = off)
input string           InpFilePrefix    = "XAUA_bars";   // Output file prefix (MQL5\Files)

//+------------------------------------------------------------------+
//| Write one timeframe to CSV. Returns rows written, -1 on failure. |
//+------------------------------------------------------------------+
int ExportTimeframe(const string symbol, const ENUM_TIMEFRAMES tf, const int bars,
                    const string suffix)
  {
   MqlRates   rates[];
   ArraySetAsSeries(rates, true);
   int want = (int)MathMin(MathMax(10, bars), 100000);
   int copied = CopyRates(symbol, tf, 0, want, rates);
   if(copied <= 0)
     {
      PrintFormat("[EXPORT] no data for %s %s (error %d)", symbol,
                  EnumToString(tf), GetLastError());
      return -1;
     }

   string fileName = StringFormat("%s_%s_%s.csv", InpFilePrefix, symbol, suffix);
   int h = FileOpen(fileName, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
     {
      PrintFormat("[EXPORT] cannot open %s (error %d)", fileName, GetLastError());
      return -1;
     }

   FileWrite(h, "time;open;high;low;close;tick_volume;spread;real_volume");
   for(int i = copied - 1; i >= 0; i--)
     {
      FileWrite(h, StringFormat("%s;%.*f;%.*f;%.*f;%.*f;%I64d;%d;%I64d",
                                TimeToString(rates[i].time, TIME_DATE | TIME_SECONDS),
                                _Digits, rates[i].open,
                                _Digits, rates[i].high,
                                _Digits, rates[i].low,
                                _Digits, rates[i].close,
                                rates[i].tick_volume,
                                (int)rates[i].spread,
                                rates[i].real_volume));
     }
   FileClose(h);
   PrintFormat("[EXPORT] %s %s: %d bars -> MQL5\\Files\\%s", symbol, EnumToString(tf),
               copied, fileName);
   return copied;
  }

//+------------------------------------------------------------------+
void OnStart()
  {
   string symbol = InpSymbol;
   if(StringLen(symbol) == 0)
      symbol = _Symbol;

   if(!SymbolSelect(symbol, true))
     {
      PrintFormat("[EXPORT] symbol %s unavailable", symbol);
      return;
     }

   int rows = ExportTimeframe(symbol, InpTimeframe, InpBars,
                              StringSubstr(EnumToString(InpTimeframe), 7));
   if(rows < 0)
      Print("[EXPORT] failed - check that history for this symbol/timeframe is downloaded");
   else
      PrintFormat("[EXPORT] done: %d rows, digits=%d point=%.5f tick=%d",
                  rows, _Digits, _Point, (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS));

   if(InpSecondTf != PERIOD_CURRENT && InpSecondTf != InpTimeframe)
      ExportTimeframe(symbol, InpSecondTf, InpBars,
                      StringSubstr(EnumToString(InpSecondTf), 7));
  }
//+------------------------------------------------------------------+
