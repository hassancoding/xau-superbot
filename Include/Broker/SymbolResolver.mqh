//+------------------------------------------------------------------+
//|                                               SymbolResolver.mqh |
//|  L0 - resolves the requested or chart symbol using broker data.  |
//+------------------------------------------------------------------+
#ifndef XAUA_SYMBOLRESOLVER_MQH
#define XAUA_SYMBOLRESOLVER_MQH

class CXASymbolResolver
  {
private:
   bool              IsTradable(const string name, string &reason)
     {
      if(StringLen(name) == 0)
        {
         reason = "symbol name is empty";
         return false;
        }

      if(SymbolInfoInteger(name, SYMBOL_SELECT) == 0 && !SymbolSelect(name, true))
        {
         reason = StringFormat("symbol '%s' is not available", name);
         return false;
        }

      if(SymbolInfoDouble(name, SYMBOL_VOLUME_MIN) <= 0.0)
        {
         reason = StringFormat("symbol '%s' has no tradable volume", name);
         return false;
        }

      ENUM_SYMBOL_TRADE_MODE mode = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(name, SYMBOL_TRADE_MODE);
      if(mode == SYMBOL_TRADE_MODE_DISABLED || mode == SYMBOL_TRADE_MODE_CLOSEONLY)
        {
         reason = StringFormat("symbol '%s' does not allow new trades", name);
         return false;
        }

      return true;
     }

public:
   bool              Resolve(const string overrideName, string &symbol, string &reason)
     {
      symbol = "";
      reason = "";

      string requested = overrideName;
      if(StringLen(requested) == 0)
         requested = _Symbol;

      if(!IsTradable(requested, reason))
        {
         if(StringLen(overrideName) == 0)
            reason = "chart " + reason;
         return false;
        }

      symbol = requested;
      return true;
     }
  };

#endif // XAUA_SYMBOLRESOLVER_MQH
