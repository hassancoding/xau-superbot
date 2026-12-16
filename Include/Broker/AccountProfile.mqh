//+------------------------------------------------------------------+
//|                                                AccountProfile.mqh|
//|  L0 - Account Capability Profile (ACP). Everything here is read  |
//|  from the terminal at runtime: no broker facts are hard-coded.   |
//|  Provides: volume limits, cost model (cost-in-R), tier, filling  |
//|  mode, stops/freeze levels and the startup capability self-test. |
//+------------------------------------------------------------------+
#ifndef XAUA_ACCOUNTPROFILE_MQH
#define XAUA_ACCOUNTPROFILE_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"

class CXAAccountProfile
  {
private:
   SXAAccountProfile m_p;
   string            m_symbol;
   CXAConfig        *m_cfg;
   double            m_valuePerPrice;   // account ccy per 1.0 price unit, 1 lot
   double            m_commissionEst;
   double            m_spreadHist[];
   int               m_spreadHistCount;

   //--- commission estimate from the account's own closed deals ---
   double            EstimateCommissionPerLot()
     {
      if(m_cfg != NULL && m_cfg.commissionKnown)
         return m_cfg.commissionPerLot;

      datetime from = TimeCurrent() - 30 * 86400;
      if(!HistorySelect(from, TimeCurrent() + 60))
         return 0.0;

      int total = HistoryDealsTotal();
      double commSum = 0.0;
      double volSum  = 0.0;
      for(int i = 0; i < total; i++)
        {
         ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0)
            continue;
         if(HistoryDealGetString(ticket, DEAL_SYMBOL) != m_symbol)
            continue;
         long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
            continue;
         double vol  = HistoryDealGetDouble(ticket, DEAL_VOLUME);
         double comm = HistoryDealGetDouble(ticket, DEAL_COMMISSION);
         if(vol <= 0.0)
            continue;
         commSum += comm;
         volSum  += vol;
        }
      if(volSum <= 0.0)
         return 0.0;
      return commSum / volSum;
     }

public:
                     CXAAccountProfile()
     {
      m_cfg = NULL;
      m_symbol = "";
      m_valuePerPrice = 0.0;
      m_commissionEst = 0.0;
      m_spreadHistCount = 0;
      m_p.Reset();
     }

   void              Bind(CXAConfig *cfg) { m_cfg = cfg; }

   //--- periodic broker/symbol spec re-verification (blueprint 4) --
   //  Brokers change volume steps, stops levels and filling modes at
   //  runtime (weekend maintenance, symbol migration). The EA must
   //  notice instead of trading a stale profile.
   bool              Reverify(const string symbol, string &why)
     {
      why = "";
      if(StringLen(m_symbol) == 0 || symbol != m_symbol)
        { why = "symbol identity changed"; return false; }

      long tradeModeSym = SymbolInfoInteger(symbol, SYMBOL_TRADE_MODE);
      if(tradeModeSym == SYMBOL_TRADE_MODE_DISABLED)
        { why = "symbol trading disabled by broker"; return false; }
      if(SymbolInfoInteger(symbol, SYMBOL_SELECT) == 0)
        { why = "symbol no longer selected in Market Watch"; return false; }
      if(AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) == 0)
        { why = "account trading no longer allowed"; return false; }

      double volMin   = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
      double volStep  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
      double volMax   = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
      double tickSize = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      long   digits   = SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      long   stops    = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
      long   filling  = SymbolInfoInteger(symbol, SYMBOL_FILLING_MODE);

      if(MathAbs(volMin - m_p.volumeMin) > 1e-8 || MathAbs(volStep - m_p.volumeStep) > 1e-8 ||
         MathAbs(volMax - m_p.volumeMax) > 1e-8)
        {
         why = StringFormat("volume spec changed: min %.4f->%.4f step %.4f->%.4f max %.2f->%.2f",
                            m_p.volumeMin, volMin, m_p.volumeStep, volStep, m_p.volumeMax, volMax);
         return false;
        }
      if(MathAbs(tickSize - m_p.tickSize) > 1e-12 || digits != m_p.digits)
        {
         why = StringFormat("price grid changed: tick %.5f->%.5f digits %I64d->%I64d",
                            m_p.tickSize, tickSize, m_p.digits, digits);
         return false;
        }
      if(stops != m_p.stopsLevel)
        {
         why = StringFormat("stops level changed: %I64d->%I64d pts", m_p.stopsLevel, stops);
         return false;
        }
      if(filling != m_p.fillingMask)
        { why = "filling mode mask changed"; return false; }
      return true;
     }


   //--- build the profile ------------------------------------------
   bool              Build(const string symbol)
     {
      m_symbol = symbol;
      m_p.Reset();

      m_p.currency    = AccountInfoString(ACCOUNT_CURRENCY);
      m_p.equity      = AccountInfoDouble(ACCOUNT_EQUITY);
      m_p.balance     = AccountInfoDouble(ACCOUNT_BALANCE);
      m_p.freeMargin  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      m_p.leverage    = AccountInfoInteger(ACCOUNT_LEVERAGE);
      m_p.marginMode  = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
      m_p.tradeAllowed= (AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) != 0);
      m_p.expertAllowed = (AccountInfoInteger(ACCOUNT_TRADE_EXPERT) != 0);
      m_p.tradeMode   = (long)AccountInfoInteger(ACCOUNT_TRADE_MODE);
      m_p.isDemo      = (m_p.tradeMode == ACCOUNT_TRADE_MODE_DEMO ||
                         m_p.tradeMode == ACCOUNT_TRADE_MODE_CONTEST);

      m_p.tickSize     = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      m_p.tickValue    = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
      m_p.contractSize = SymbolInfoDouble(symbol, SYMBOL_TRADE_CONTRACT_SIZE);
      m_p.volumeMin    = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
      m_p.volumeMax    = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
      m_p.volumeStep   = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
      m_p.digits       = SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      m_p.stopsLevel   = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
      m_p.freezeLevel  = SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL);
      m_p.fillingMask  = (long)SymbolInfoInteger(symbol, SYMBOL_FILLING_MODE);
      m_p.execMode     = (ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(symbol, SYMBOL_TRADE_EXEMODE);

      if(m_p.tickSize <= 0.0)
         m_p.tickSize = XA_Point(symbol);
      if(m_p.tickValue <= 0.0 && m_p.contractSize > 0.0)
        {
         // Some feeds report an empty tick value until the first tick.
         // Fallback: profit-currency value of one tick per lot.
         m_p.tickValue = m_p.contractSize * m_p.tickSize;
         PrintFormat("[ACP] WARNING: SYMBOL_TRADE_TICK_VALUE empty for %s, fallback %.5f",
                     symbol, m_p.tickValue);
        }
      if(m_p.tickSize <= 0.0 || m_p.tickValue <= 0.0 || m_p.volumeMin <= 0.0)
        {
         PrintFormat("[ACP] FAILED: tick/volume metadata unusable for %s", symbol);
         return false;
        }

      m_valuePerPrice = m_p.tickValue / m_p.tickSize;
      m_commissionEst = EstimateCommissionPerLot();
      m_p.commissionPerLot = m_commissionEst;
      m_p.valid = true;

      PrintFormat("[ACP] %s | %s | equity=%.2f %s | lev=1:%I64d | %s | vol %.2f/%.2f/%.2f | stopLvl=%I64d frzLvl=%I64d | comm/lot=%.3f",
                  symbol, m_p.currency, m_p.equity, m_p.currency, m_p.leverage,
                  (m_p.marginMode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ? "HEDGING" : "NETTING"),
                  m_p.volumeMin, m_p.volumeStep, m_p.volumeMax,
                  m_p.stopsLevel, m_p.freezeLevel, m_commissionEst);
      return true;
     }

   //--- getters ----------------------------------------------------
   SXAAccountProfile Profile() { return m_p; }
   string            Currency()      const { return m_p.currency; }
   double            Equity()        const { return m_p.equity; }
   double            Balance()       const { return m_p.balance; }
   double            FreeMargin()    const { return m_p.freeMargin; }
   double            ValuePerPrice() const { return m_valuePerPrice; }
   double            TickSize()      const { return m_p.tickSize; }
   double            TickValue()     const { return m_p.tickValue; }
   double            VolumeMin()     const { return m_p.volumeMin; }
   double            VolumeStep()    const { return m_p.volumeStep; }
   double            CommissionPerLot() const { return m_commissionEst; }
   long              StopsLevelPoints() const { return m_p.stopsLevel; }
   long              FreezeLevelPoints() const { return m_p.freezeLevel; }
   bool              IsHedging()     const { return (m_p.marginMode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING); }
   bool              IsDemo()        const { return m_p.isDemo; }
   bool              TradingAllowed()const { return (m_p.tradeAllowed && m_p.expertAllowed); }

   void              RefreshEquity()
     {
      m_p.equity     = AccountInfoDouble(ACCOUNT_EQUITY);
      m_p.balance    = AccountInfoDouble(ACCOUNT_BALANCE);
      m_p.freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
     }

   ENUM_XA_TIER      Tier() const
     {
      double eq = m_p.equity;
      if(m_cfg != NULL)
        {
         if(eq < m_cfg.microTierEquity)
            return XA_TIER_MICRO;
         if(eq < m_cfg.standardTierEquity)
            return XA_TIER_SMALL;
        }
      return XA_TIER_STANDARD;
     }

   string            TierToString() const
     {
      ENUM_XA_TIER t = Tier();
      if(t == XA_TIER_MICRO)    return "MICRO";
      if(t == XA_TIER_SMALL)    return "SMALL";
      return "STANDARD";
     }

   //--- filling type supported by this symbol ----------------------
   ENUM_ORDER_TYPE_FILLING FillingType() const
     {
      if((m_p.fillingMask & SYMBOL_FILLING_FOK) != 0)
         return ORDER_FILLING_FOK;
      if((m_p.fillingMask & SYMBOL_FILLING_IOC) != 0)
         return ORDER_FILLING_IOC;
      return ORDER_FILLING_RETURN;
     }

   //--- minimum stop distance the broker accepts -------------------
   double            MinStopDistance() const
     {
      double point = XA_Point(m_symbol);
      double lvl   = (double)m_p.stopsLevel * point;
      double spr   = XA_Spread(m_symbol);
      // Broker level plus current spread plus one tick of safety.
      return MathMax(lvl, spr) + m_p.tickSize;
     }

   double            StopDistanceFromLevels() const
     {
      return (double)m_p.stopsLevel * XA_Point(m_symbol);
     }

   double            FreezeDistance() const
     {
      return (double)m_p.freezeLevel * XA_Point(m_symbol);
     }

   //--- price equivalent of the round-turn commission --------------
   double            CommissionPrice() const
     {
      return XA_SafeDiv(m_commissionEst, m_valuePerPrice, 0.0);
     }

   //--- total round-trip cost in price units -----------------------
   double            CostPrice() const
     {
      double spread = XA_Spread(m_symbol);
      double slip   = 0.0;
      if(m_cfg != NULL)
         slip = m_cfg.slippagePointsEst * XA_Point(m_symbol);
      double cost = spread + CommissionPrice() + slip;
      //--- G3 cost stress: model a harsher venue without touching the venue --
      if(m_cfg != NULL && m_cfg.costStressFactor > 0.0)
         cost *= m_cfg.costStressFactor;
      return cost;
     }

   //--- cost expressed in R (fraction of stop distance) ------------
   double            CostR(const double stopDistance) const
     {
      if(stopDistance <= 0.0)
         return 999.0;
      return CostPrice() / stopDistance;
     }

   //--- loss in account currency for a volume at a stop distance ---
   double            LossForVolume(const double volume, const double stopDistance) const
     {
      if(volume <= 0.0 || stopDistance <= 0.0)
         return 0.0;
      double lossAbs = stopDistance * m_valuePerPrice * volume + m_commissionEst * volume;
      return lossAbs;
     }

   //--- OrderCalcProfit cross-check (buy leg) ----------------------
   double            CalcProfitBuy(const double volume, const double openPrice, const double closePrice) const
     {
      double profit = 0.0;
      if(!OrderCalcProfit(ORDER_TYPE_BUY, m_symbol, volume, openPrice, closePrice, profit))
         return 0.0;
      return profit;
     }

   //--- volume from risk; never rounds up, never widens risk -------
   double            VolumeForRisk(const double riskMoney, const double stopDistance, bool &minLotTooLarge)
     {
      minLotTooLarge = false;
      if(riskMoney <= 0.0 || stopDistance <= 0.0 || m_valuePerPrice <= 0.0)
        {
         minLotTooLarge = true;
         return 0.0;
        }
      double lossPerLot = stopDistance * m_valuePerPrice + m_commissionEst;
      if(lossPerLot <= 0.0)
        {
         minLotTooLarge = true;
         return 0.0;
        }
      double raw = riskMoney / lossPerLot;
      double vol = XA_NormVolumeDown(m_symbol, raw);
      if(vol <= 0.0)
        {
         minLotTooLarge = true;
         return 0.0;
        }
      // final guard: measured loss must stay inside the risk budget
      double loss = LossForVolume(vol, stopDistance);
      if(loss > riskMoney * 1.0001)
        {
         double reduced = XA_NormVolumeDown(m_symbol, vol - m_p.volumeStep);
         if(reduced <= 0.0)
           {
            minLotTooLarge = true;
            return 0.0;
           }
         vol = reduced;
        }
      return vol;
     }

   //--- spread statistics (rolling, sampled once per M1 bar) -------
   void              SampleSpread()
     {
      double sp = XA_SpreadPoints(m_symbol);
      int size = ArraySize(m_spreadHist);
      if(size < 240)
        {
         ArrayResize(m_spreadHist, size + 1);
         m_spreadHist[size] = sp;
        }
      else
        {
         for(int i = 1; i < size; i++)
            m_spreadHist[i - 1] = m_spreadHist[i];
         m_spreadHist[size - 1] = sp;
        }
      m_spreadHistCount = ArraySize(m_spreadHist);
     }

   double            SpreadPercentile()
     {
      int n = ArraySize(m_spreadHist);
      if(n < 20)
         return -1.0;
      double cur = XA_SpreadPoints(m_symbol);
      int below = 0;
      for(int i = 0; i < n; i++)
         if(m_spreadHist[i] <= cur)
            below++;
      return 100.0 * (double)below / (double)n;
     }

   double            MedianSpreadPoints()
     {
      int n = ArraySize(m_spreadHist);
      if(n < 5)
         return -1.0;
      double copy[];
      ArrayResize(copy, n);
      for(int i = 0; i < n; i++)
         copy[i] = m_spreadHist[i];
      ArraySort(copy);
      return copy[n / 2];
     }

   //--- trade-permission probe: terminal / account / program ---------
   //--- The three levels are checked separately because they fail for
   //--- different reasons and each is fixed differently by the operator.
   bool              PermissionOk(string &why) const
     {
      why = "";
      if(!(bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
        { why = "terminal AutoTrading button is OFF"; return false; }
      if(!(bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))
        { why = "account trading disabled by server"; return false; }
      if(!(bool)AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
        { why = "expert trading disabled for account"; return false; }
      if(!(bool)MQLInfoInteger(MQL_TRADE_ALLOWED))
        { why = "program not allowed to trade (EA properties: Allow Algo Trading)"; return false; }
      return true;
     }

   void              PrintPermissions() const
     {
      PrintFormat("[ACP] permissions: terminal=%d account=%d accountExpert=%d program=%d",
                  (int)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED),
                  (int)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED),
                  (int)AccountInfoInteger(ACCOUNT_TRADE_EXPERT),
                  (int)MQLInfoInteger(MQL_TRADE_ALLOWED));
     }

   //--- startup capability self-test -------------------------------
   bool              SelfTest(const string symbol, string &reason)
     {
      bool transient = false;
      return SelfTest(symbol, reason, transient);
     }

   //--- extended variant. `transient` separates "the terminal/account is
   //--- not ready yet" (AutoTrading just switched on, symbol still closed,
   //--- no quotes, margin not settled) from a genuine configuration
   //--- defect. Transient failures must not latch TRADING_DISABLED: the
   //--- operator cannot clear a latch without reloading the EA, and a
   //--- permission that arrives one second late would otherwise stop the
   //--- EA for the whole session.
   bool              SelfTest(const string symbol, string &reason, bool &transient)
     {
      reason = "";
      transient = false;

      if(!m_p.valid)
        { reason = "ACP not built"; return false; }
      if(!m_p.tradeAllowed)
        { reason = "account trading disabled"; return false; }
      if(!m_p.expertAllowed)
        { reason = "expert trading disabled for account"; return false; }

      ENUM_SYMBOL_TRADE_MODE tm = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(symbol, SYMBOL_TRADE_MODE);
      if(tm == SYMBOL_TRADE_MODE_DISABLED)
        { reason = "symbol trade mode disabled"; transient = true; return false; }
      if(tm == SYMBOL_TRADE_MODE_CLOSEONLY)
        { reason = "symbol is close-only"; return false; }

      // 1) OrderCalcProfit round trip
      double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
      if(ask <= 0.0)
        { reason = "no ask price (market closed?)"; transient = true; return false; }
      double probeDist = MathMax(200.0 * XA_Point(symbol), MinStopDistance() * 3.0);
      double profit = CalcProfitBuy(m_p.volumeMin, ask, ask - probeDist);
      if(profit >= 0.0)
        { reason = "OrderCalcProfit sanity failed (long probe not negative)"; return false; }

      // 2) OrderCheck on a hypothetical order
      MqlTradeRequest req;
      MqlTradeCheckResult chk;
      ZeroMemory(req);
      ZeroMemory(chk);
      req.action       = TRADE_ACTION_DEAL;
      req.symbol       = symbol;
      req.volume       = m_p.volumeMin;
      req.type         = ORDER_TYPE_BUY;
      req.price        = ask;
      req.sl           = XA_NormPrice(symbol, ask - probeDist);
      req.tp           = XA_NormPrice(symbol, ask + probeDist);
      req.deviation    = 50;
      req.magic        = 0;
      req.type_filling = FillingType();

      bool checked = OrderCheck(req, chk);
      if(!checked && chk.retcode != TRADE_RETCODE_DONE && chk.retcode != TRADE_RETCODE_PLACED)
        {
         reason = StringFormat("OrderCheck rejected: %I64u %s", chk.retcode, chk.comment);
         if(chk.retcode == TRADE_RETCODE_CLIENT_DISABLES_AT || chk.retcode == TRADE_RETCODE_SERVER_DISABLES_AT ||
            chk.retcode == TRADE_RETCODE_TRADE_DISABLED     || chk.retcode == TRADE_RETCODE_MARKET_CLOSED     ||
            chk.retcode == TRADE_RETCODE_PRICE_OFF          || chk.retcode == TRADE_RETCODE_CONNECTION)
            transient = true;   // "not now" rather than "bad request"
         return false;
        }

      // 3) margin sanity
      double margin = 0.0;
      if(!OrderCalcMargin(ORDER_TYPE_BUY, symbol, m_p.volumeMin, ask, margin))
        { reason = "OrderCalcMargin failed"; transient = true; return false; }
      if(margin > 0.0 && margin > m_p.freeMargin)
        { reason = "free margin below minimum lot margin"; return false; }

      PrintFormat("[ACP] SelfTest OK | cost=%.2f price (%.3f R at %.0f pts) | filling=%d",
                  CostPrice(), XA_SafeDiv(CostPrice(), probeDist, 0.0),
                  XA_PriceToPoints(symbol, probeDist), (int)FillingType());
      return true;
     }
  };

#endif // XAUA_ACCOUNTPROFILE_MQH
//+-------------------------------------------------------------