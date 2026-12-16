//+------------------------------------------------------------------+
//|                                             PositionManager.mqh  |
//|  Blueprint 9.1 - ONE management engine per position.             |
//|  Stop-loss is a one-way ratchet: it may only move toward profit. |
//|  Trailing take-profit extends the target only while momentum     |
//|  and structure stay healthy, capped by R and by hold time.       |
//|  All modifications respect stops/freeze levels and a rate limit. |
//+------------------------------------------------------------------+
#ifndef XAUA_POSITIONMANAGER_MQH
#define XAUA_POSITIONMANAGER_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"
#include "../Broker/AccountProfile.mqh"
#include "../Structure/StructureEngine.mqh"
#include "ExecutionEngine.mqh"

struct SXAPosState
  {
   ulong             ticket;
   long              magic;
   ENUM_XA_STRATEGY  strategy;
   ENUM_XA_DIR       dir;
   double            entry;
   double            initialStop;
   double            initialRisk;
   double            tp1;
   double            tp2;
   double            tp3;
   double            bestPrice;
   double            bestR;
   datetime          openedAt;
   datetime          lastModify;
   bool              partialDone;
   bool              tpExtended;
   int               extensions;

   void Reset()
     {
      ticket=0; magic=0; strategy=XA_STRAT_NONE; dir=XA_DIR_NONE;
      entry=0.0; initialStop=0.0; initialRisk=0.0; tp1=0.0; tp2=0.0; tp3=0.0;
      bestPrice=0.0; bestR=0.0; openedAt=0; lastModify=0;
      partialDone=false; tpExtended=false; extensions=0;
     }
  };

class CXAPositionManager
  {
private:
   CXAConfig          *m_cfg;
   CXAAccountProfile  *m_acp;
   CXAExecutionEngine *m_exec;
   CXAStructureEngine *m_st;
   string              m_symbol;
   SXAPosState         m_states[];

   bool              FindState(const ulong ticket, int &index)
     {
      for(int i = 0; i < ArraySize(m_states); i++)
         if(m_states[i].ticket == ticket)
           {
            index = i;
            return true;
           }
      index = -1;
      return false;
     }

   bool              IsOurs(const ulong ticket)
     {
      if(!PositionSelectByTicket(ticket))
         return false;
      if(PositionGetString(POSITION_SYMBOL) != m_symbol)
         return false;
      long magic = PositionGetInteger(POSITION_MAGIC);
      return (magic >= m_cfg.magicBase && magic < m_cfg.magicBase + 64);
     }

   SXAPosState       MakeState(const ulong ticket)
     {
      SXAPosState st;
      st.Reset();
      st.ticket = ticket;
      st.magic  = PositionGetInteger(POSITION_MAGIC);
      st.strategy = (ENUM_XA_STRATEGY)(st.magic - m_cfg.magicBase);
      st.dir    = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? XA_DIR_BUY : XA_DIR_SELL;
      st.entry  = PositionGetDouble(POSITION_PRICE_OPEN);
      st.initialStop = PositionGetDouble(POSITION_SL);
      st.tp1    = PositionGetDouble(POSITION_TP);
      st.tp2    = st.tp1;
      st.tp3    = st.tp1;
      st.initialRisk = MathAbs(st.entry - st.initialStop);
      if(st.initialRisk <= 0.0)
         st.initialRisk = MathMax(XA_ATR(m_symbol, PERIOD_M1, 14, 1), m_acp.MinStopDistance());
      st.bestPrice = st.entry;
      st.bestR = 0.0;
      st.openedAt = (datetime)PositionGetInteger(POSITION_TIME);
      st.lastModify = 0;
      return st;
     }

   //--- minimum allowed SL distance from current price -----------
   double            MinTrailDistance(const double atr)
     {
      double spread = XA_Spread(m_symbol);
      double d1 = spread * m_cfg.trailMinSpreadMult;
      double d2 = atr * m_cfg.trailMinAtrMult;
      double d3 = m_acp.MinStopDistance();
      return MathMax(MathMax(d1, d2), d3);
     }

public:
                     CXAPositionManager()
     {
      m_cfg = NULL;
      m_acp = NULL;
      m_exec = NULL;
      m_st = NULL;
      m_symbol = "";
     }

   void              Bind(CXAConfig *cfg, CXAAccountProfile *acp, CXAExecutionEngine *exec,
                          CXAStructureEngine *st, const string symbol)
     {
      m_cfg = cfg;
      m_acp = acp;
      m_exec = exec;
      m_st = st;
      m_symbol = symbol;
      ArrayResize(m_states, 0);
     }

   int               TrackedCount() const { return ArraySize(m_states); }

   //--- initial (structural) stop of a tracked position -----------
   bool              InitialStop(const ulong ticket, double &stop) const
     {
      for(int i = 0; i < ArraySize(m_states); i++)
         if(m_states[i].ticket == ticket)
           {
            stop = m_states[i].initialStop;
            return (stop > 0.0);
           }
      stop = 0.0;
      return false;
     }


   //--- restart recovery: adopt existing EA positions -------------
   void              Sync()
     {
      // drop states whose position no longer exists
      for(int i = ArraySize(m_states) - 1; i >= 0; i--)
        {
         if(!IsOurs(m_states[i].ticket))
           {
            for(int k = i; k < ArraySize(m_states) - 1; k++)
               m_states[k] = m_states[k + 1];
            ArrayResize(m_states, ArraySize(m_states) - 1);
           }
        }
      // adopt untracked positions (restart or manual action)
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong t = PositionGetTicket(i);
         if(t == 0 || !IsOurs(t))
            continue;
         int idx = -1;
         if(FindState(t, idx))
            continue;
         int n = ArraySize(m_states);
         ArrayResize(m_states, n + 1);
         m_states[n] = MakeState(t);
         PrintFormat("[POSMGR] adopted position %I64u strategy=%s entry=%.2f sl=%.2f tp=%.2f",
                     t, XA_StrategyToString(m_states[n].strategy), m_states[n].entry,
                     m_states[n].initialStop, m_states[n].tp1);
        }
     }

   //--- register right after a successful fill -------------------
   void              Register(const ulong ticket, const SXASetup &s)
     {
      if(ticket == 0)
         return;
      if(!PositionSelectByTicket(ticket))
         return;
      int idx = -1;
      if(FindState(ticket, idx))
         return;

      SXAPosState st = MakeState(ticket);
      st.strategy = s.strategy;
      st.dir = s.direction;
      st.entry = (PositionGetDouble(POSITION_PRICE_OPEN) > 0.0) ? PositionGetDouble(POSITION_PRICE_OPEN) : s.entry;
      st.tp1 = s.tp1;
      st.tp2 = s.tp2;
      st.tp3 = s.tp3;
      st.initialStop = s.stop;
      st.initialRisk = MathAbs(st.entry - s.stop);
      int n = ArraySize(m_states);
      ArrayResize(m_states, n + 1);
      m_states[n] = st;
     }

   //--- main management pass -------------------------------------
   void              Manage(const double atr, const SXARegimeInfo &regime)
     {
      if(m_cfg == NULL || atr <= 0.0)
         return;

      for(int i = ArraySize(m_states) - 1; i >= 0; i--)
        {
         ulong ticket = m_states[i].ticket;
         if(!IsOurs(ticket))
            continue;
         if(!PositionSelectByTicket(ticket))
            continue;

         SXAPosState st = m_states[i];
         double price = (st.dir == XA_DIR_BUY) ? SymbolInfoDouble(m_symbol, SYMBOL_BID)
                                               : SymbolInfoDouble(m_symbol, SYMBOL_ASK);
         if(price <= 0.0)
            continue;

         double sl = PositionGetDouble(POSITION_SL);
         double tp = PositionGetDouble(POSITION_TP);
         double risk = st.initialRisk;
         if(risk <= 0.0)
            continue;

         double rNow = (st.dir == XA_DIR_BUY) ? (price - st.entry) / risk : (st.entry - price) / risk;
         if(rNow > st.bestR)
           {
            st.bestR = rNow;
            st.bestPrice = price;
           }
         if(st.bestPrice <= 0.0)
            st.bestPrice = price;

         //--- 1. time stop ----------------------------------------
         if(m_cfg.timeStopEnabled && st.openedAt > 0)
           {
            int heldMin = (int)((TimeCurrent() - st.openedAt) / 60);
            if(heldMin >= m_cfg.timeStopMin && rNow < 0.2)
              {
               string why = "";
               if(m_exec.Close(ticket, 0.0, why))
                  PrintFormat("[POSMGR] time stop closed %I64u after %d min", ticket, heldMin);
               continue;
              }
           }

         //--- 2. partial at TP1 (A/B parameter, off by default) ----
         if(m_cfg.partialAtTp1 && !st.partialDone && st.tp1 > 0.0)
           {
            bool reached = (st.dir == XA_DIR_BUY) ? (price >= st.tp1) : (price <= st.tp1);
            if(reached)
              {
               double vol = PositionGetDouble(POSITION_VOLUME) * (m_cfg.partialPct / 100.0);
               string why = "";
               if(m_exec.Close(ticket, vol, why))
                 {
                  st.partialDone = true;
                  PrintFormat("[POSMGR] partial close %.2f lots at TP1 on %I64u", vol, ticket);
                 }
               if(!PositionSelectByTicket(ticket))
                  continue;
              }
           }

         //--- 3. trailing take-profit -----------------------------
         if(m_cfg.tpExtensionEnabled && st.tp1 > 0.0 && tp > 0.0)
           {
            double approach = m_cfg.tp1ApproachAtr * atr;
            bool near = (st.dir == XA_DIR_BUY) ? (price >= st.tp1 - approach) : (price <= st.tp1 + approach);
            int heldMin = (st.openedAt > 0) ? (int)((TimeCurrent() - st.openedAt) / 60) : 0;
            if(near && heldMin <= m_cfg.tpMaxHoldMin)
              {
               bool momentumOk = (regime.valid &&
                                  ((st.dir == XA_DIR_BUY && (regime.regime == XA_REGIME_TREND_UP || regime.regime == XA_REGIME_BREAKOUT)) ||
                                   (st.dir == XA_DIR_SELL && (regime.regime == XA_REGIME_TREND_DOWN || regime.regime == XA_REGIME_BREAKOUT))));
               double maxRprice = (st.dir == XA_DIR_BUY) ? st.entry + m_cfg.tpMaxR * risk
                                                         : st.entry - m_cfg.tpMaxR * risk;
               if(momentumOk)
                 {
                  double candidate = tp;
                  if(st.extensions == 0 && st.tp2 > 0.0 && ((st.dir == XA_DIR_BUY && st.tp2 > tp) || (st.dir == XA_DIR_SELL && st.tp2 < tp)))
                     candidate = st.tp2;
                  else
                     if(st.tp3 > 0.0 && ((st.dir == XA_DIR_BUY && st.tp3 > tp) || (st.dir == XA_DIR_SELL && st.tp3 < tp)))
                        candidate = st.tp3;

                  if((st.dir == XA_DIR_BUY && candidate > tp && candidate <= maxRprice) ||
                     (st.dir == XA_DIR_SELL && candidate < tp && candidate >= maxRprice))
                    {
                     if(TimeCurrent() - st.lastModify >= m_cfg.trailIntervalSec)
                       {
                        string why = "";
                        if(m_exec.ModifyStops(ticket, sl, candidate, why))
                          {
                           st.tpExtended = true;
                           st.extensions++;
                           st.lastModify = TimeCurrent();
                           PrintFormat("[POSMGR] TP extended to %.2f on %I64u (ext %d)", candidate, ticket, st.extensions);
                           tp = candidate;
                          }
                       }
                    }
                 }
               else
                 {
                  // momentum faded: tighten hard, do not extend
                  st.bestR = MathMax(st.bestR, rNow);
                 }
              }
           }

         //--- 4. trailing stop (one-way ratchet) ------------------
         if(m_cfg.trailEnabled && m_cfg.trailMode != XA_TRAIL_OFF)
           {
            if(TimeCurrent() - st.lastModify < m_cfg.trailIntervalSec)
              {
               m_states[i] = st;
               continue;
              }

            double minDist = MinTrailDistance(atr);
            double candidate = 0.0;
            bool   have = false;

            // break-even plus costs
            if((m_cfg.trailMode == XA_TRAIL_BE_PLUS || m_cfg.trailMode == XA_TRAIL_COMBINED) &&
               rNow >= m_cfg.breakevenR)
              {
               double cost = m_acp.CostPrice();
               candidate = (st.dir == XA_DIR_BUY) ? st.entry + cost : st.entry - cost;
               have = true;
              }

            // structure trail
            if((m_cfg.trailMode == XA_TRAIL_STRUCTURE || m_cfg.trailMode == XA_TRAIL_COMBINED) && m_st != NULL)
              {
               double structSl = 0.0;
               if(st.dir == XA_DIR_BUY)
                 {
                  double sw = m_st.LastSwingLow(0);
                  if(sw > 0.0)
                     structSl = sw - m_cfg.trailAtrBuffer * atr;
                 }
               else
                 {
                  double sh = m_st.LastSwingHigh(0);
                  if(sh > 0.0)
                     structSl = sh + m_cfg.trailAtrBuffer * atr;
                 }
               if(structSl > 0.0)
                 {
                  if(!have || (st.dir == XA_DIR_BUY ? structSl > candidate : structSl < candidate))
                     candidate = structSl;
                  have = true;
                 }
              }

            // ATR chandelier
            if(m_cfg.trailMode == XA_TRAIL_ATR || m_cfg.trailMode == XA_TRAIL_COMBINED)
              {
               double mult = m_cfg.trailAtrBuffer + (m_cfg.trailMode == XA_TRAIL_ATR ? 1.5 : 1.0);
               double chand = (st.dir == XA_DIR_BUY) ? st.bestPrice - mult * atr
                                                     : st.bestPrice + mult * atr;
               if(!have || (st.dir == XA_DIR_BUY ? chand > candidate : chand < candidate))
                  candidate = chand;
               have = true;
              }

            // step by R
            if(m_cfg.trailMode == XA_TRAIL_STEP_R)
              {
               double steps = MathFloor(MathMax(st.bestR, 0.0) / m_cfg.stepR);
               if(steps >= 1.0)
                 {
                  double locked = (steps - 1.0) * m_cfg.stepR;
                  candidate = (st.dir == XA_DIR_BUY) ? st.entry + locked * risk
                                                     : st.entry - locked * risk;
                  have = true;
                 }
              }

            // time decay tightening
            if(m_cfg.trailMode == XA_TRAIL_TIME_DECAY && st.openedAt > 0)
              {
               int heldMin = (int)((TimeCurrent() - st.openedAt) / 60);
               if(heldMin >= m_cfg.timeDecayStartMin)
                 {
                  double mult = MathMax(0.25, 1.0 - 0.05 * (heldMin - m_cfg.timeDecayStartMin) / 5.0);
                  candidate = (st.dir == XA_DIR_BUY) ? st.bestPrice - mult * atr
                                                     : st.bestPrice + mult * atr;
                  have = true;
                 }
              }

            if(have)
              {
               // enforce the noise floor from the current price
               double floor = minDist;
               if(st.dir == XA_DIR_BUY)
                 {
                  if(candidate > price - floor)
                     candidate = price - floor;
                 }
               else
                 {
                  if(candidate < price + floor)
                     candidate = price + floor;
                 }

               double stepPts = m_cfg.trailStepPoints * XA_Point(m_symbol);
               bool improves = (sl <= 0.0) ? true
                               : (st.dir == XA_DIR_BUY ? (candidate > sl + stepPts - 1e-9)
                                                       : (candidate < sl - stepPts + 1e-9));
               // never move away from profit
               if(st.dir == XA_DIR_BUY && candidate <= st.entry - risk)
                  improves = false;
               if(st.dir == XA_DIR_SELL && candidate >= st.entry + risk)
                  improves = false;

               if(improves)
                 {
                  string why = "";
                  if(m_exec.ModifyStops(ticket, candidate, tp, why))
                    {
                     st.lastModify = TimeCurrent();
                     if(m_cfg.verbose)
                        PrintFormat("[POSMGR] SL %.2f -> %.2f on %I64u (R=%.2f)", sl, candidate, ticket, rNow);
                    }
                  else
                     if(m_cfg.verbose && StringLen(why) > 0)
                        PrintFormat("[POSMGR] SL skip %I64u: %s", ticket, why);
                 }
              }
           }

         m_states[i] = st;
        }
     }

   //--- flatten everything (weekend / emergency) -----------------
   void              FlattenAll(const string reason)
     {
      for(int i = ArraySize(m_states) - 1; i >= 0; i--)
        {
         ulong t = m_states[i].ticket;
         if(!PositionSelectByTicket(t))
            continue;
         string why = "";
         if(m_exec.Close(t, 0.0, why))
            PrintFormat("[POSMGR] closed %I64u: %s", t, reason);
        }
     }
  };

#endif // XAUA_POSITIONMANAGER_MQH
//+------------------------------------------------------------------+
