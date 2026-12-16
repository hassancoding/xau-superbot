//+------------------------------------------------------------------+
//|                                                 RiskManager.mqh  |
//|  L6 - the Risk Governor. Independent of strategies and of the    |
//|  arbiter: it can veto everything. Hard rules only tighten.       |
//|  Contains: position sizing, drawdown guard, loss budgets,        |
//|  cooldowns, trade counters and the latched kill switch.          |
//+------------------------------------------------------------------+
#ifndef XAUA_RISKMANAGER_MQH
#define XAUA_RISKMANAGER_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"
#include "../Core/StateMachine.mqh"
#include "../Broker/AccountProfile.mqh"
#include "AdaptiveRisk.mqh"

class CXARiskManager
  {
private:
   CXAConfig         *m_cfg;
   CXAAccountProfile *m_acp;
   CXAStateMachine   *m_sm;
   string             m_symbol;

   double            m_dayStartEquity;
   double            m_weekStartEquity;
   double            m_monthStartEquity;
   double            m_peakEquity;

   double            m_dayRealized;
   double            m_weekRealized;
   double            m_monthRealized;

   int               m_tradesToday;
   int               m_tradesThisSession;
   int               m_consecLosses;
   int               m_consecWins;

   datetime          m_dayKey;
   int               m_weekKey;
   int               m_monthKey;

   datetime          m_cooldownUntil;
   bool              m_dailyEmergency;
   bool              m_dailyWarned;

   int               m_orderFailures;
   bool              m_killTripped;
   string            m_killReason;
   bool              m_aPlusRequired;

   ENUM_XA_SESSION   m_session;

   string            m_stateFile;
   datetime          m_lastPersist;
   bool              m_stateDegraded;

   //--- adaptive sizing: the governor owns the decision, so the last
   //--- chosen size and its factor breakdown stay queryable (panel,
   //--- logs, and the trade record).
   CXAAdaptiveRisk   m_adaptive;
   double            m_lastRiskPct;
   string            m_lastRiskNote;

   //  Only live/demo charts persist: tester and optimizer runs must stay
   //  hermetic so gate G1 (deterministic replay) remains meaningful.
   bool              PersistenceEnabled() const
     {
      if((bool)MQLInfoInteger(MQL_TESTER))
         return false;
      if((bool)MQLInfoInteger(MQL_OPTIMIZATION))
         return false;
      return true;
     }

   //--- restart safety: budgets and counters must survive a restart   //  Blueprint 7 requires hard limits that cannot be reset accidentally.
   //  A terminal restart is exactly such an accident, so the governor
   //  snapshots itself to <prefix>riskstate.csv and restores only values
   //  that belong to the current day/week/month.
   void              PersistState()
     {
      if(m_cfg == NULL)
         return;
      if(PersistenceEnabled() == false)
         return;
      datetime now = TimeCurrent();
      if(m_lastPersist > 0 && now - m_lastPersist < 60)
         return;
      m_lastPersist = now;

      int h = FileOpen(m_stateFile, FILE_WRITE | FILE_TXT | FILE_ANSI);
      if(h == INVALID_HANDLE)
        {
         PrintFormat("[RISK] cannot persist state to %s (error %d)", m_stateFile, GetLastError());
         return;
        }
      FileWrite(h, StringFormat("day=%I64d", (long)m_dayKey));
      FileWrite(h, StringFormat("week=%d", m_weekKey));
      FileWrite(h, StringFormat("month=%d", m_monthKey));
      FileWrite(h, StringFormat("peak=%.2f", m_peakEquity));
      FileWrite(h, StringFormat("dayStart=%.2f", m_dayStartEquity));
      FileWrite(h, StringFormat("weekStart=%.2f", m_weekStartEquity));
      FileWrite(h, StringFormat("monthStart=%.2f", m_monthStartEquity));
      FileWrite(h, StringFormat("dayRealized=%.2f", m_dayRealized));
      FileWrite(h, StringFormat("weekRealized=%.2f", m_weekRealized));
      FileWrite(h, StringFormat("monthRealized=%.2f", m_monthRealized));
      FileWrite(h, StringFormat("tradesToday=%d", m_tradesToday));
      FileWrite(h, StringFormat("tradesSession=%d", m_tradesThisSession));
      FileWrite(h, StringFormat("consecLosses=%d", m_consecLosses));
      FileWrite(h, StringFormat("consecWins=%d", m_consecWins));
      FileWrite(h, StringFormat("cooldownUntil=%I64d", (long)m_cooldownUntil));
      FileClose(h);
     }

   void              LoadState()
     {
      if(m_cfg == NULL)
         return;
      if(PersistenceEnabled() == false)
         return;
      if(!FileIsExist(m_stateFile))
         return;

      int h = FileOpen(m_stateFile, FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
      if(h == INVALID_HANDLE)
        {
         m_stateDegraded = true;
         m_aPlusRequired = true;
         PrintFormat("[RISK] state file unreadable -> A+ score required today");
         return;
        }

      long   day = 0, cooldown = 0;
      int    week = 0, month = 0, tradesToday = 0, tradesSession = 0;
      int    consecLosses = 0, consecWins = 0;
      double peak = 0.0, dayStart = 0.0, weekStart = 0.0, monthStart = 0.0;
      double dayReal = 0.0, weekReal = 0.0, monthReal = 0.0;
      int    parsed = 0;

      while(!FileIsEnding(h))
        {
         string line = FileReadString(h);
         if(StringLen(line) < 3)
            continue;
         string kv[];
         if(StringSplit(line, '=', kv) != 2)
            continue;
         string key = kv[0];
         string val = kv[1];
         if(key == "day")            { day = (long)StringToInteger(val); parsed++; }
         else if(key == "week")           week = (int)StringToInteger(val);
         else if(key == "month")          month = (int)StringToInteger(val);
         else if(key == "peak")           peak = StringToDouble(val);
         else if(key == "dayStart")       dayStart = StringToDouble(val);
         else if(key == "weekStart")      weekStart = StringToDouble(val);
         else if(key == "monthStart")     monthStart = StringToDouble(val);
         else if(key == "dayRealized")    dayReal = StringToDouble(val);
         else if(key == "weekRealized")   weekReal = StringToDouble(val);
         else if(key == "monthRealized")  monthReal = StringToDouble(val);
         else if(key == "tradesToday")    tradesToday = (int)StringToInteger(val);
         else if(key == "tradesSession")  tradesSession = (int)StringToInteger(val);
         else if(key == "consecLosses")   consecLosses = (int)StringToInteger(val);
         else if(key == "consecWins")     consecWins = (int)StringToInteger(val);
         else if(key == "cooldownUntil")  cooldown = (long)StringToInteger(val);
        }
      FileClose(h);

      if(parsed == 0)
        {
         m_stateDegraded = true;
         m_aPlusRequired = true;
         PrintFormat("[RISK] state file was empty/corrupt -> A+ score required today");
         return;
        }

      datetime dk = DayKeyOf(TimeCurrent());
      int wk = WeekKeyOf(TimeCurrent());
      int mk = MonthKeyOf(TimeCurrent());

      // restore only what belongs to the running period: a stale day must
      // not carry yesterday's loss budget into today (nor vice versa).
      if(day == (long)dk)
        {
         m_dayRealized   = dayReal;
         m_tradesToday   = tradesToday;
         m_tradesThisSession = tradesSession;
         m_consecLosses  = consecLosses;
         m_consecWins    = consecWins;
         if(dayStart > 0.0)
            m_dayStartEquity = dayStart;
         if(cooldown > (long)TimeCurrent())
            m_cooldownUntil = (datetime)cooldown;
        }
      if(week == wk)
        {
         m_weekRealized = weekReal;
         if(weekStart > 0.0)
            m_weekStartEquity = weekStart;
        }
      if(month == mk)
        {
         m_monthRealized = monthReal;
         if(monthStart > 0.0)
            m_monthStartEquity = monthStart;
        }
      if(peak > m_peakEquity)
         m_peakEquity = peak;

      PrintFormat("[RISK] restored state: day %.2f | week %.2f | month %.2f | "
                  "trades today %d | consec losses %d | maxDD ref %.2f",
                  m_dayRealized, m_weekRealized, m_monthRealized, m_tradesToday,
                  m_consecLosses, m_peakEquity);
     }

   datetime          DayKeyOf(const datetime t) const
     {
      MqlDateTime dt;
      TimeToStruct(t, dt);
      dt.hour = 0;
      dt.min = 0;
      dt.sec = 0;
      return StructToTime(dt);
     }

   int               MonthKeyOf(const datetime t) const
     {
      MqlDateTime dt;
      TimeToStruct(t, dt);
      return dt.year * 100 + dt.mon;
     }

   int               WeekKeyOf(const datetime t) const
     {
      MqlDateTime dt;
      TimeToStruct(t, dt);
      return dt.year * 100 + (dt.day_of_year / 7);
     }

public:
                     CXARiskManager()
     {
      m_symbol = "";
      m_cfg = NULL;
      m_acp = NULL;
      m_sm = NULL;
      m_dayStartEquity = 0.0;
      m_weekStartEquity = 0.0;
      m_monthStartEquity = 0.0;
      m_peakEquity = 0.0;
      m_dayRealized = 0.0;
      m_weekRealized = 0.0;
      m_monthRealized = 0.0;
      m_tradesToday = 0;
      m_tradesThisSession = 0;
      m_consecLosses = 0;
      m_consecWins = 0;
      m_dayKey = 0;
      m_weekKey = 0;
      m_monthKey = 0;
      m_cooldownUntil = 0;
      m_dailyEmergency = false;
      m_dailyWarned = false;
      m_orderFailures = 0;
      m_killTripped = false;
      m_killReason = "";
      m_aPlusRequired = false;
      m_session = XA_SESS_CLOSED;
      m_stateFile = "";
      m_lastPersist = 0;
      m_stateDegraded = false;
      m_lastRiskPct = 0.0;
      m_lastRiskNote = "";
     }

   void              Bind(CXAConfig *cfg, CXAAccountProfile *acp, CXAStateMachine *sm,
                          const double equity, const string symbol)
     {
      m_cfg = cfg;
      m_acp = acp;
      m_sm = sm;
      m_symbol = symbol;
      m_dayStartEquity = equity;
      m_weekStartEquity = equity;
      m_monthStartEquity = equity;
      m_peakEquity = equity;
      m_dayKey = DayKeyOf(TimeCurrent());
      m_weekKey = WeekKeyOf(TimeCurrent());
      m_monthKey = MonthKeyOf(TimeCurrent());
      m_stateFile = cfg.logPrefix + "riskstate.csv";
      m_adaptive.Bind(cfg);
      LoadState();
     }

   //--- the AI sizing layer: last decision, for the panel and logs ---
   double            LastRiskPercent() const { return m_lastRiskPct; }
   string            LastRiskNote() const { return m_lastRiskNote; }
   string            AdaptiveDescription() const { return m_adaptive.Describe(); }

   //--- roll windows ---------------------------------------------
   void              OnTickHousekeeping(const ENUM_XA_SESSION session)
     {
      m_session = session;
      datetime now = TimeCurrent();
      datetime dk = DayKeyOf(now);
      if(dk != m_dayKey)
        {
         m_dayKey = dk;
         m_dayStartEquity = m_acp.Equity();
         m_dayRealized = 0.0;
         m_tradesToday = 0;
         m_tradesThisSession = 0;
         m_dailyEmergency = false;
         m_dailyWarned = false;
         m_aPlusRequired = false;
         //--- The consecutive-loss brake is a *daily* stop. Without this reset
         //--- the counter can only be cleared by a winning trade, while a
         //--- winning trade is exactly what the counter blocks: two losses in
         //--- a row would shut the EA down for the rest of the run (D-029).
         m_consecLosses = 0;
        }
      int wk = WeekKeyOf(now);
      if(wk != m_weekKey)
        {
         m_weekKey = wk;
         m_weekStartEquity = m_acp.Equity();
         m_weekRealized = 0.0;
        }
      int mk = MonthKeyOf(now);
      if(mk != m_monthKey)
        {
         m_monthKey = mk;
         m_monthStartEquity = m_acp.Equity();
         m_monthRealized = 0.0;
        }
      double eq = m_acp.Equity();
      if(eq > m_peakEquity)
         m_peakEquity = eq;
      PersistState();
     }

   void              OnSessionChanged(const ENUM_XA_SESSION session)
     {
      if(session != m_session)
        {
         m_session = session;
         m_tradesThisSession = 0;
        }
     }

   //--- closed-trade accounting ----------------------------------
   void              OnTradeClosed(const double profit)
     {
      m_dayRealized += profit;
      m_weekRealized += profit;
      m_monthRealized += profit;

      if(profit < 0.0)
        {
         m_consecLosses++;
         m_consecWins = 0;
         int cd = m_cfg.cooldownLossSec;
         if(m_cooldownUntil < TimeCurrent() + cd)
            m_cooldownUntil = TimeCurrent() + cd;
        }
      else
        {
         m_consecWins++;
         m_consecLosses = 0;
        }
      m_tradesToday++;
      m_tradesThisSession++;
      m_lastPersist = 0;      // a close must be persisted immediately
      PersistState();
     }

   void              OnEntryPlaced()
     {
      m_tradesToday++;
      m_tradesThisSession++;
      PersistState();
     }

   void              OnOrderFailure() { m_orderFailures++; }
   void              OnOrderSuccess() { m_orderFailures = 0; }

   //--- drawdown / budget evaluation ------------------------------
   double            DrawdownPercent() const
     {
      double eq = m_acp.Equity();
      if(m_peakEquity <= 0.0)
         return 0.0;
      return 100.0 * (m_peakEquity - eq) / m_peakEquity;
     }

   double            DailyLossPercent() const
     {
      if(m_dayStartEquity <= 0.0)
         return 0.0;
      double loss = m_dayStartEquity - m_acp.Equity();
      return (loss > 0.0) ? 100.0 * loss / m_dayStartEquity : 0.0;
     }

   bool              DailyLossWarning() const
     {
      return (DailyLossPercent() >= m_cfg.dailyWarnPct);
     }

   bool              APlusRequired() const { return m_aPlusRequired; }
   double            CooldownRemaining() const
     {
      return (m_cooldownUntil > TimeCurrent()) ? (double)(m_cooldownUntil - TimeCurrent()) : 0.0;
     }

   //--- kill switch ----------------------------------------------
   void              TripKill(const string reason)
     {
      if(!m_killTripped)
         PrintFormat("[KILL] %s", reason);
      m_killTripped = true;
      m_killReason = reason;
      if(m_sm != NULL)
         m_sm.Disable(reason);
     }

   bool              IsKillTripped() const { return m_killTripped; }
   string            KillReason() const { return m_killReason; }
   int               ConsecutiveLosses() const { return m_consecLosses; }
   int               TradesToday() const { return m_tradesToday; }

   //--- hard gates: returns false + reason when a trade is banned
   bool              CanTrade(string &reason)
     {
      reason = "";
      if(m_cfg == NULL || m_acp == NULL)
        {
         reason = "risk not bound";
         return false;
        }
      if(m_killTripped)
        {
         reason = "kill switch: " + m_killReason;
         return false;
        }
      if(m_sm != NULL && (m_sm.IsDisabled() || m_sm.IsEmergency()))
        {
         reason = "state machine latched";
         return false;
        }
      if(!m_acp.TradingAllowed())
        {
         reason = "trading not permitted";
         TripKill("account/terminal trading permission revoked");
         return false;
        }
      if(!m_cfg.allowRealMoney && !m_acp.IsDemo())
        {
         reason = "real-money account not authorised in inputs";
         return false;
        }

      double dd = DrawdownPercent();
      if(dd >= m_cfg.maxDrawdownPct)
        {
         reason = StringFormat("drawdown %.2f%% >= limit %.2f%%", dd, m_cfg.maxDrawdownPct);
         TripKill(reason);
         return false;
        }
      double daily = DailyLossPercent();
      if(daily >= m_cfg.dailyEmergencyPct)
        {
         m_dailyEmergency = true;
         reason = StringFormat("daily loss %.2f%% >= emergency %.2f%%", daily, m_cfg.dailyEmergencyPct);
         TripKill(reason);
         return false;
        }
      if(m_dailyEmergency)
        {
         reason = "daily emergency latched";
         return false;
        }

      double weekLoss = (m_weekStartEquity > 0.0 && m_acp.Equity() < m_weekStartEquity)
                        ? 100.0 * (m_weekStartEquity - m_acp.Equity()) / m_weekStartEquity : 0.0;
      if(weekLoss >= m_cfg.weeklyLossPct)
        {
         reason = "weekly loss budget exhausted";
         return false;
        }
      double monthLoss = (m_monthStartEquity > 0.0 && m_acp.Equity() < m_monthStartEquity)
                         ? 100.0 * (m_monthStartEquity - m_acp.Equity()) / m_monthStartEquity : 0.0;
      if(monthLoss >= m_cfg.monthlyLossPct)
        {
         reason = "monthly loss budget exhausted";
         return false;
        }

      if(m_consecLosses >= m_cfg.maxConsecutiveLoss)
        {
         reason = StringFormat("%d consecutive losses (limit %d)", m_consecLosses, m_cfg.maxConsecutiveLoss);
         return false;
        }
      if(CooldownRemaining() > 0.0)
        {
         reason = StringFormat("cooldown %.0fs remaining", CooldownRemaining());
         return false;
        }
      ENUM_XA_TIER tier = m_acp.Tier();
      int maxDay = m_cfg.EffectiveMaxTradesPerDay(tier);
      if(m_tradesToday >= maxDay)
        {
         reason = StringFormat("daily trade cap reached (%d)", maxDay);
         return false;
        }
      if(m_tradesThisSession >= m_cfg.maxTradesPerSession)
        {
         reason = "session trade cap reached";
         return false;
        }

      // equity-curve throttle: only ever reduces activity
      if(dd > m_cfg.maxDrawdownPct * 0.5)
         m_aPlusRequired = true;
      if(DailyLossWarning())
         m_aPlusRequired = true;

      return true;
     }

   //--- preflight: can this account/broker fund one minimum-lot trade?
   //--- Answers the only question a small account asks: how large a stop
   //--- fits inside the per-trade risk budget. Nothing here trades.
   void              PrintFeasibility()
     {
      double riskPct   = MathMin(m_cfg.riskPercent, m_cfg.riskHardCapPct);   // mirrors BuildVolume ceiling
      double equity    = m_acp.Equity();
      double riskMoney = equity * riskPct / 100.0;
      double minLot    = m_acp.VolumeMin();
      double vpp       = m_acp.ValuePerPrice();
      if(equity <= 0.0 || minLot <= 0.0 || vpp <= 0.0)
        {
         PrintFormat("[RISK] feasibility: unavailable (equity=%.2f minLot=%.2f valuePerPrice=%.5f)",
                     equity, minLot, vpp);
         return;
        }
      double lossPerPrice = minLot * vpp;                     // loss per 1.00 of stop at min lot
      double maxStopPrice = (lossPerPrice > 0.0) ? riskMoney / lossPerPrice : 0.0;
      double maxStopPts   = XA_PriceToPoints(m_symbol, maxStopPrice);
      string ccy          = m_acp.Currency();
      PrintFormat("[RISK] feasibility: equity %.2f %s | budget %.2f %s (%.2f%%) | min lot %.2f | risk/price %.4f %s | max fundable stop %.0f pts",
                  equity, ccy, riskMoney, ccy, riskPct, minLot, lossPerPrice, ccy, maxStopPts);
      //--- the number above is the CEILING, not the size every trade takes:
      //--- with adaptive sizing on, the governor chooses inside the envelope.
      PrintFormat("[RISK] %s | considered-setup scale %.2fx",
                  m_adaptive.Describe(), m_cfg.considerRiskScale);

      //--- equity required to fund a representative XAU M5 stop at this risk %
      double stops[4] = {500.0, 1000.0, 2000.0, 3000.0};
      string line = "";
      for(int i = 0; i < 4; i++)
        {
         double stopPrice = XA_PointsToPrice(m_symbol, stops[i]);
         double need      = (riskPct > 0.0) ? stopPrice * lossPerPrice * 100.0 / riskPct : 0.0;
         line += StringFormat("%.0f pts = %.0f %s", stops[i], need, ccy);
         if(i < 3)
            line += " | ";
        }
      PrintFormat("[RISK] equity needed to fund min lot at %.2f%% risk: %s", riskPct, line);

      if(maxStopPts < 500.0)
         PrintFormat("[RISK] WARNING: this account funds only a %.0f pt stop at min lot, while typical XAU M5 stops are far wider - most setups will be refused as MIN_LOT_TOO_LARGE. Options: more equity, a lower-risk broker contract, a higher InpRiskPercentPerTrade, or InpMinLotTolerance > 1.0 (an explicit, logged risk waiver).",
                     maxStopPts);

      //--- high-risk profile is allowed, but never silently: state the
      //--- arithmetic of a losing streak at the configured size.
      if(riskPct >= 2.0)
        {
         double oneLoss   = riskMoney;
         double twoLoss   = equity * (1.0 - (1.0 - riskPct / 100.0) * (1.0 - riskPct / 100.0));
         double fourLoss  = equity * (1.0 - MathPow(1.0 - riskPct / 100.0, 4.0));
         PrintFormat("[RISK] WARNING: aggressive profile - %.2f%% of equity per trade (%.2f %s on %.2f %s). One loss -%.2f, two consecutive losses -%.2f (%.1f%%), four consecutive losses -%.2f (%.1f%%). Daily emergency %.2f%%, max drawdown %.2f%%.",
                     riskPct, riskMoney, m_acp.Currency(), equity, m_acp.Currency(),
                     oneLoss, twoLoss, 100.0 * twoLoss / equity, fourLoss, 100.0 * fourLoss / equity,
                     m_cfg.dailyEmergencyPct, m_cfg.maxDrawdownPct);
        }
     }

   //--- sizing: never raises risk, never widens stops -------------
   bool              BuildVolume(const SXASetup &s, const double atr,
                                 const SXARiskContext &riskCtx,
                                 double &volume, ENUM_XA_REJECT &why, string &note)
     {
      volume = 0.0;
      why = XA_REJ_NONE;
      note = "";

      double stopDist = MathAbs(s.entry - s.stop);
      if(stopDist <= 0.0)
        {
         why = XA_REJ_STRATEGY_INVALID;
         note = "zero stop distance";
         return false;
        }

      ENUM_XA_TIER tier = m_acp.Tier();
      //--- Hard ceiling first. InpRiskPercentPerTrade is now the MAXIMUM a
      //--- trade may risk; the adaptive layer decides how far below it this
      //--- particular setup sits. With InpAdaptiveRisk=false the decision
      //--- collapses to the old fixed-size behaviour, so the A/B is clean.
      double ceiling = MathMin(m_cfg.riskPercent, m_cfg.riskHardCapPct);   // explicit ceiling
      if(tier == XA_TIER_MICRO)
         ceiling = MathMin(ceiling, m_cfg.riskPercent);   // tiers only tighten
      double considerScale = s.considered ? m_cfg.considerRiskScale : 1.0;
      string riskNote = "";
      double riskPct = m_adaptive.Scale(riskCtx, ceiling, considerScale, riskNote);
      m_lastRiskPct  = riskPct;
      m_lastRiskNote = riskNote;

      double riskMoney = m_acp.Equity() * riskPct / 100.0;
      if(riskMoney <= 0.0)
        {
         why = XA_REJ_RISK_LIMIT;
         note = "no risk budget";
         return false;
        }

      bool tooLarge = false;
      double vol = m_acp.VolumeForRisk(riskMoney, stopDist, tooLarge);
      if((tooLarge || vol <= 0.0) && m_cfg.minLotTolerance > 1.0)
        {
         //--- Broker minimum lot can exceed the exact risk budget on small
         //--- accounts. The tolerance is an explicit, logged waiver: it never
         //--- widens the stop and never allows more than budget x tolerance.
         double relaxedRisk = riskMoney * m_cfg.minLotTolerance;
         bool   tooLarge2   = false;
         double vol2        = m_acp.VolumeForRisk(relaxedRisk, stopDist, tooLarge2);
         double loss2       = (vol2 > 0.0) ? m_acp.LossForVolume(vol2, stopDist) : 0.0;
         if(!tooLarge2 && vol2 > 0.0 && loss2 <= relaxedRisk * 1.0001)
           {
            PrintFormat("[RISK] min-lot waiver: strict budget %.2f %s, min lot %.2f risks %.2f %s (%.2f%% of equity) at %.0f pts stop, tolerance %.2fx",
                        riskMoney, m_acp.Currency(), vol2, loss2, m_acp.Currency(),
                        (m_acp.Equity() > 0.0 ? 100.0 * loss2 / m_acp.Equity() : 0.0),
                        XA_PriceToPoints(m_symbol, stopDist), m_cfg.minLotTolerance);
            vol      = vol2;
            tooLarge = false;
           }
        }
      if(tooLarge || vol <= 0.0)
        {
         why = XA_REJ_MIN_LOT_TOO_LARGE;
         note = StringFormat("risk %.2f %s cannot fund min lot at %.0f pts stop",
                             riskMoney, m_acp.Currency(),
                             XA_PriceToPoints(m_symbol, stopDist));
         return false;
        }

      // margin check before the order is built
      double margin = 0.0;
      if(!OrderCalcMargin((s.direction == XA_DIR_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,
                          m_symbol, vol, s.entry, margin))
        {
         why = XA_REJ_MARGIN;
         note = "OrderCalcMargin failed";
         return false;
        }
      if(margin > m_acp.FreeMargin() * m_cfg.maxMarginFrac)
        {
         why = XA_REJ_MARGIN;
         note = StringFormat("margin %.2f %s above %.0f%% of free margin %.2f %s",
                             margin, m_acp.Currency(), m_cfg.maxMarginFrac * 100.0,
                             m_acp.FreeMargin(), m_acp.Currency());
         return false;
        }

      volume = vol;
      return true;
     }
  };

#endif // XAUA_RISKMANAGER_MQH
//+------------------------------------------------------------------+
