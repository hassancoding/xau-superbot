//+------------------------------------------------------------------+
//|                                               SymbolResolver.mqh |
//|  L0 - finds the broker's spot gold symbol without hard-coding    |
//|  any broker, suffix or contract convention.                      |
//|  Ambiguity is refused, not guessed.                              |
//+------------------------------------------------------------------+
#ifndef XAUA_SYMBOLRESOLVER_MQH
#define XAUA_SYMBOLRESOLVER_MQH

class CXASymbolResolver
  {
private:
   string            m_candidates[];
   int               m_scores[];
   int               m_count;

   bool              IsVisibleInMarketWatch(const string name)
     {
      return SymbolSelect(name, true);
     }

   int               ScoreSymbol(const string name)
     {
      if(SymbolInfoInteger(name, SYMBOL_SELECT) == 0)
         return -1000;

      string base  = SymbolInfoString(name, SYMBOL_CURRENCY_BASE);
      string quote = SymbolInfoString(name, SYMBOL_CURRENCY_PROFIT);
      string path  = SymbolInfoString(name, SYMBOL_PATH);
      string desc  = SymbolInfoString(name, SYMBOL_DESCRIPTION);
      string up    = name;
      StringToUpper(up);
      string descUp = desc;
      StringToUpper(descUp);

      bool baseGold = (base == "XAU" || StringFind(up, "XAU") >= 0 || StringFind(descUp, "GOLD") >= 0);
      if(!baseGold)
         return -1000;

      int score = 0;
      if(base == "XAU")                 score += 20;
      if(quote == "USD")                score += 20;
      if(up == "XAUUSD")                score += 40;
      if(StringFind(up, "XAUUSD") == 0) score += 20;
      if(StringFind(up, "FUT") >= 0)    score -= 80;   // futures path, not spot
      if(StringFind(up, "Z") == StringLen(up) - 1) score -= 10;
      if(StringFind(descUp, "FUTURE") >= 0) score -= 80;
      string pathUp = path;
      StringToUpper(pathUp);
      if(StringFind(pathUp, "METAL") >= 0) score += 10;

      ENUM_SYMBOL_TRADE_MODE tm = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(name, SYMBOL_TRADE_MODE);
      if(tm == SYMBOL_TRADE_MODE_DISABLED)
         score -= 50;
      else
         score += 5;

      if(SymbolInfoDouble(name, SYMBOL_VOLUME_MIN) <= 0.0)
         score -= 50;
      return score;
     }

public:
                     CXASymbolResolver() { m_count = 0; }

   //--- resolve; empty override means automatic --------------------
   bool              Resolve(const string overrideName, string &symbol, string &reason)
     {
      symbol = "";
      reason = "";
      m_count = 0;

      // 1) explicit pin wins, but must be a valid tradable symbol
      if(StringLen(overrideName) > 0)
        {
         if(SymbolInfoInteger(overrideName, SYMBOL_SELECT) == 0)
           {
            if(!SymbolSelect(overrideName, true))
              {
               reason = StringFormat("pinned symbol '%s' not available", overrideName);
               return false;
              }
           }
         if(SymbolInfoDouble(overrideName, SYMBOL_VOLUME_MIN) <= 0.0)
           {
            reason = StringFormat("pinned symbol '%s' has no tradable volume", overrideName);
            return false;
           }
         symbol = overrideName;
         return true;
        }

      // 2) the chart symbol is the operator's implicit choice. When the chart
      //    is already a spot-gold instrument we take it as-is instead of
      //    scanning 1600+ catalogue entries: it is deterministic, it is what
      //    the operator is looking at, and the strategy tester only ever
      //    carries real quote data for _Symbol.
      if(StringLen(_Symbol) > 0 && ScoreSymbol(_Symbol) > -1000)
        {
         symbol = _Symbol;
         reason = "";
         return true;
        }

      // 2b) inside the tester there is no catalogue to scan - only the tested
      //     symbol has synchronised data, so enumerating SymbolsTotal() is
      //     both pointless and unsafe there.
      if((bool)MQLInfoInteger(MQL_TESTER))
        {
         reason = StringFormat("tester symbol '%s' is not spot gold - set InpSymbolOverride",
                               _Symbol);
         return false;
        }

      // 2c) scan the full broker catalogue
      int total = SymbolsTotal(false);
      int best  = -1000;
      int bestIdx = -1;
      int second = -1000;

      ArrayResize(m_candidates, 0);
      ArrayResize(m_scores, 0);

      for(int i = 0; i < total; i++)
        {
         string name = SymbolName(i, false);
         if(StringLen(name) == 0)
            continue;
         int sc = ScoreSymbol(name);
         if(sc <= -1000)
            continue;
         int n = ArraySize(m_candidates);
         ArrayResize(m_candidates, n + 1);
         ArrayResize(m_scores, n + 1);
         m_candidates[n] = name;
         m_scores[n] = sc;
         m_count = n + 1;
         if(sc > best)
           {
            second = best;
            best = sc;
            bestIdx = n;
           }
         else
            if(sc > second)
               second = sc;
        }

      if(bestIdx < 0)
        {
         reason = "no XAU/spot gold symbol found in the broker catalogue";
         return false;
        }

      // ambiguity guard: two near-equal candidates and no explicit pin
      if(best == second && m_count > 1)
        {
         string list = "";
         for(int i = 0; i < m_count; i++)
            if(m_scores[i] == best)
               list += (StringLen(list) > 0 ? ", " : "") + m_candidates[i];
         reason = "ambiguous gold symbols: " + list + " - set InpSymbolOverride explicitly";
         return false;
        }

      if(best < 0)
        {
         reason = StringFormat("best gold candidate '%s' scored %d (not tradable)", m_candidates[bestIdx], best);
         return false;
        }

      symbol = m_candidates[bestIdx];
      if(!SymbolSelect(symbol, true))
        {
         reason = StringFormat("cannot add '%s' to Market Watch", symbol);
         return false;
        }
      return true;
     }

   void              PrintCandidates()
     {
      PrintFormat("[SYMBOL] %d gold-like candidates considered", m_count);
      for(int i = 0; i < m_count; i++)
         if(m_scores[i] > 0)
            PrintFormat("   %-20s score=%d", m_candidates[i], m_scores[i]);
     }
  };

#endif // XAUA_SYMBOLRESOLVER_MQH
//+------------------------------------------------------------------+
