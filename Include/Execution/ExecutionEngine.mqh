//+------------------------------------------------------------------+
//|                                            ExecutionEngine.mqh   |
//|  L7 - order validation, sending, retcode mapping and recovery.   |
//|  Retries are bounded. Nothing here may widen a stop or raise     |
//|  risk: on doubt the answer is CANCEL.                            |
//+------------------------------------------------------------------+
#ifndef XAUA_EXECUTION_MQH
#define XAUA_EXECUTION_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"
#include "../Core/StateMachine.mqh"
#include "../Broker/AccountProfile.mqh"
#include "../Broker/SessionClock.mqh"

enum ENUM_XA_RETRY
  {
   XA_RETRY_NONE = 0,
   XA_RETRY_AGAIN,
   XA_RETRY_CANCEL,
   XA_RETRY_DISABLE
  };

struct SXAExecResult
  {
   bool     success;
   ulong    order;
   ulong    deal;
   ulong    positionTicket;
   double   price;
   double   volume;
   uint     retcode;
   bool     pending;
   string   comment;

   void Reset()
     {
      success=false; order=0; deal=0; positionTicket=0; price=0.0; volume=0.0;
      retcode=0; pending=false; comment="";
     }
  };

ENUM_XA_RETRY XA_ClassifyRetcode(const uint code)
  {
   switch(code)
     {
      case TRADE_RETCODE_REQUOTE:
      case TRADE_RETCODE_PRICE_CHANGED:
      case TRADE_RETCODE_PRICE_OFF:
      case TRADE_RETCODE_TIMEOUT:
      case TRADE_RETCODE_CONNECTION:
      case TRADE_RETCODE_TOO_MANY_REQUESTS:
         return XA_RETRY_AGAIN;

      case TRADE_RETCODE_TRADE_DISABLED:
      case TRADE_RETCODE_MARKET_CLOSED:
      case TRADE_RETCODE_CLIENT_DISABLES_AT:
      case TRADE_RETCODE_SERVER_DISABLES_AT:
      case TRADE_RETCODE_INVALID_FILL:
      case TRADE_RETCODE_INVALID_EXPIRATION:
         return XA_RETRY_DISABLE;

      case TRADE_RETCODE_INVALID:
      case TRADE_RETCODE_INVALID_VOLUME:
      case TRADE_RETCODE_INVALID_PRICE:
      case TRADE_RETCODE_INVALID_STOPS:
      case TRADE_RETCODE_NO_MONEY:
      case TRADE_RETCODE_POSITION_CLOSED:
      case TRADE_RETCODE_LONG_ONLY:
      case TRADE_RETCODE_SHORT_ONLY:
      case TRADE_RETCODE_CLOSE_ONLY:
         return XA_RETRY_CANCEL;

      default:
         return XA_RETRY_CANCEL;
     }
  }

class CXAOrderValidator
  {
private:
   CXAConfig         *m_cfg;
   CXAAccountProfile *m_acp;
   string             m_symbol;

public:
                     CXAOrderValidator() { m_cfg = NULL; m_acp = NULL; m_symbol = ""; }
   void              Bind(CXAConfig *cfg, CXAAccountProfile *acp, const string symbol)
     {
      m_cfg = cfg;
      m_acp = acp;
      m_symbol = symbol;
     }

   //--- full pre-trade validation ---------------------------------
   bool              Validate(const SXASetup &s, const double volume,
                              const double atr, string &reason)
     {
      reason = "";
      if(!s.valid)
        {
         reason = "invalid setup";
         return false;
        }
      if(volume <= 0.0)
        {
         reason = "zero volume";
         return false;
        }

      double vmin = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      double vmax = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
      double vstep = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
      if(volume < vmin || (vmax > 0.0 && volume > vmax))
        {
         reason = "volume outside symbol limits";
         return false;
        }
      if(vstep > 0.0 && MathAbs(MathRound(volume / vstep) * vstep - volume) > vstep * 0.01)
        {
         reason = "volume not aligned to step";
         return false;
        }

      ENUM_SYMBOL_TRADE_MODE tm = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(m_symbol, SYMBOL_TRADE_MODE);
      if(tm == SYMBOL_TRADE_MODE_DISABLED || tm == SYMBOL_TRADE_MODE_CLOSEONLY)
        {
         reason = "symbol not tradable";
         return false;
        }

      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(ask <= 0.0 || bid <= 0.0)
        {
         reason = "no market price";
         return false;
        }

      double minStop = m_acp.MinStopDistance();
      double price = (s.direction == XA_DIR_BUY) ? ask : bid;
      long   freezeLvl = SymbolInfoInteger(m_symbol, SYMBOL_TRADE_FREEZE_LEVEL);
      double point = XA_Point(m_symbol);

      if(s.direction == XA_DIR_BUY)
        {
         if(s.stop >= s.entry - minStop)
           {
            reason = StringFormat("buy stop too close/on wrong side (min %.0f pts)",
                                  XA_PriceToPoints(m_symbol, minStop));
            return false;
           }
         if(s.tp1 > 0.0 && s.tp1 <= s.entry + minStop)
           {
            reason = "buy target too close";
            return false;
           }
        }
      else
        {
         if(s.stop <= s.entry + minStop)
           {
            reason = StringFormat("sell stop too close/on wrong side (min %.0f pts)",
                                  XA_PriceToPoints(m_symbol, minStop));
            return false;
           }
         if(s.tp1 > 0.0 && s.tp1 >= s.entry - minStop)
           {
            reason = "sell target too close";
            return false;
           }
        }

      // freeze zone: no placing inside it
      double freeze = (double)freezeLvl * point;
      if(freeze > 0.0 && MathAbs(price - s.entry) < freeze)
        {
         reason = "entry inside freeze zone";
         return false;
        }

      // spread gate (absolute or ATR-relative)
      double spread = XA_Spread(m_symbol);
      if(atr > 0.0 && XA_SafeDiv(spread, atr, 1.0) > m_cfg.maxSpreadAtrRatio)
        {
         reason = "spread/ATR above limit";
         return false;
        }
      if(m_cfg.maxSpreadPoints > 0.0 && XA_PriceToPoints(m_symbol, spread) > m_cfg.maxSpreadPoints)
        {
         reason = "absolute spread above limit";
         return false;
        }

      //--- broker-side check ---------------------------------------
      MqlTradeRequest req;
      MqlTradeCheckResult chk;
      ZeroMemory(req);
      ZeroMemory(chk);
      if(s.needsRetest)
        {
         req.action = TRADE_ACTION_PENDING;
         req.type = (s.direction == XA_DIR_BUY) ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT;
         req.price = s.entry;
         req.type_time = ORDER_TIME_SPECIFIED;
         req.expiration = TimeCurrent() + m_cfg.limitExpirySec;
        }
      else
        {
         req.action = TRADE_ACTION_DEAL;
         req.type = (s.direction == XA_DIR_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
         req.price = price;
        }
      req.symbol = m_symbol;
      req.volume = volume;
      req.sl = XA_NormPrice(m_symbol, s.stop);
      req.tp = XA_NormPrice(m_symbol, s.tp1);
      req.deviation = (ulong)m_cfg.slippagePoints;
      req.type_filling = m_acp.FillingType();

      if(!OrderCheck(req, chk))
        {
         if(chk.retcode != TRADE_RETCODE_DONE && chk.retcode != TRADE_RETCODE_PLACED)
           {
            reason = StringFormat("OrderCheck %I64u %s", chk.retcode, chk.comment);
            return false;
           }
        }
      return true;
     }
  };

class CXAExecutionEngine
  {
private:
   CXAConfig         *m_cfg;
   CXAAccountProfile *m_acp;
   CXAStateMachine   *m_sm;
   string             m_symbol;
   int                m_consecutiveFailures;

   ulong             MagicFor(const SXASetup &s) const
     {
      return (ulong)(m_cfg.magicBase + (long)s.strategy);
     }

public:
                     CXAExecutionEngine()
     {
      m_cfg = NULL;
      m_acp = NULL;
      m_sm = NULL;
      m_symbol = "";
      m_consecutiveFailures = 0;
     }

   void              Bind(CXAConfig *cfg, CXAAccountProfile *acp, CXAStateMachine *sm,
                          const string symbol)
     {
      m_cfg = cfg;
      m_acp = acp;
      m_sm = sm;
      m_symbol = symbol;
     }

   int               ConsecutiveFailures() const { return m_consecutiveFailures; }

   bool              IsOurPosition(const ulong ticket)
     {
      if(!PositionSelectByTicket(ticket))
         return false;
      if(PositionGetString(POSITION_SYMBOL) != m_symbol)
         return false;
      long magic = PositionGetInteger(POSITION_MAGIC);
      return (magic >= m_cfg.magicBase && magic < m_cfg.magicBase + 64);
     }

   int               CountOurPositions()
     {
      int count = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong t = PositionGetTicket(i);
         if(t == 0)
            continue;
         if(IsOurPosition(t))
            count++;
        }
      return count;
     }

   //--- place entry (market or pending retest limit) --------------
   bool              Open(const SXASetup &s, const double volume, const string comment,
                          SXAExecResult &result)
     {
      result.Reset();
      if(m_cfg == NULL || m_acp == NULL)
         return false;

      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      ZeroMemory(res);

      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);

      if(s.needsRetest)
        {
         req.action   = TRADE_ACTION_PENDING;
         req.type     = (s.direction == XA_DIR_BUY) ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT;
         req.price    = XA_NormPrice(m_symbol, s.entry);
         req.type_time = ORDER_TIME_SPECIFIED;
         req.expiration = TimeCurrent() + m_cfg.limitExpirySec;
        }
      else
        {
         req.action = TRADE_ACTION_DEAL;
         req.type   = (s.direction == XA_DIR_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
         req.price  = (s.direction == XA_DIR_BUY) ? ask : bid;
        }

      req.symbol        = m_symbol;
      req.volume        = volume;
      req.sl            = XA_NormPrice(m_symbol, s.stop);
      req.tp            = XA_NormPrice(m_symbol, s.tp1);
      req.deviation     = (ulong)m_cfg.slippagePoints;
      req.magic         = MagicFor(s);
      req.comment       = comment;
      req.type_filling  = m_acp.FillingType();

      bool sent = OrderSend(req, res);
      result.retcode  = res.retcode;
      result.order    = res.order;
      result.deal     = res.deal;
      result.price    = (res.price > 0.0) ? res.price : req.price;
      result.volume   = volume;
      result.pending  = s.needsRetest;
      result.comment  = res.comment;

      if(!sent && res.retcode == 0)
        {
         result.success = false;
         result.comment = "OrderSend returned false with retcode 0";
         m_consecutiveFailures++;
         return false;
        }

      bool ok = (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED ||
                 res.retcode == TRADE_RETCODE_DONE_PARTIAL);
      result.success = ok;

      if(ok)
        {
         m_consecutiveFailures = 0;
         result.positionTicket = res.order;
        }
      else
        {
         m_consecutiveFailures++;
         PrintFormat("[EXEC] failed retcode=%I64u comment=%s", res.retcode, res.comment);
         ENUM_XA_RETRY action = XA_ClassifyRetcode(res.retcode);
         if(action == XA_RETRY_DISABLE && m_sm != NULL)
            m_sm.Disable("execution disabled by server retcode " + IntegerToString((int)res.retcode));
         if(m_consecutiveFailures >= 5 && m_sm != NULL)
            m_sm.Disable("5 consecutive order failures");
        }
      return ok;
     }

   //--- modify SL/TP, validated against broker levels -------------
   bool              ModifyStops(const ulong positionTicket, const double newSl, const double newTp,
                                 string &reason)
     {
      reason = "";
      if(!PositionSelectByTicket(positionTicket))
        {
         reason = "position not found";
         return false;
        }
      long   type = PositionGetInteger(POSITION_TYPE);
      double bid  = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask  = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minStop = m_acp.MinStopDistance();
      double curSl = PositionGetDouble(POSITION_SL);
      double curTp = PositionGetDouble(POSITION_TP);

      double sl = (newSl > 0.0) ? XA_NormPrice(m_symbol, newSl) : 0.0;
      double tp = (newTp > 0.0) ? XA_NormPrice(m_symbol, newTp) : curTp;

      if(type == POSITION_TYPE_BUY)
        {
         if(sl > 0.0 && sl > bid - minStop)
           {
            reason = "SL too close to market";
            return false;
           }
         if(sl > 0.0 && curSl > 0.0 && sl <= curSl)
           {
            reason = "SL does not improve";
            return false;
           }
        }
      else
        {
         if(sl > 0.0 && sl < ask + minStop)
           {
            reason = "SL too close to market";
            return false;
           }
         if(sl > 0.0 && curSl > 0.0 && sl >= curSl)
           {
            reason = "SL does not improve";
            return false;
           }
        }

      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      ZeroMemory(res);
      req.action   = TRADE_ACTION_SLTP;
      req.symbol   = m_symbol;
      req.position = positionTicket;
      req.sl       = sl;
      req.tp       = tp;
      req.magic    = PositionGetInteger(POSITION_MAGIC);

      if(!OrderSend(req, res) || (res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_PLACED))
        {
         reason = StringFormat("modify failed %I64u %s", res.retcode, res.comment);
         return false;
        }
      return true;
     }

   //--- close whole or partial position ---------------------------
   bool              Close(const ulong positionTicket, const double volume, string &reason)
     {
      reason = "";
      if(!PositionSelectByTicket(positionTicket))
        {
         reason = "position not found";
         return false;
        }
      double curVol = PositionGetDouble(POSITION_VOLUME);
      double closeVol = (volume <= 0.0 || volume >= curVol) ? curVol : XA_NormVolumeDown(m_symbol, volume);
      if(closeVol <= 0.0)
        {
         reason = "nothing to close";
         return false;
        }

      long type = PositionGetInteger(POSITION_TYPE);
      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      ZeroMemory(res);
      req.action    = TRADE_ACTION_DEAL;
      req.position  = positionTicket;
      req.symbol    = m_symbol;
      req.volume    = closeVol;
      req.type      = (type == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      req.price     = (type == POSITION_TYPE_BUY) ? SymbolInfoDouble(m_symbol, SYMBOL_BID)
                                                  : SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      req.deviation = (ulong)m_cfg.slippagePoints;
      req.magic     = PositionGetInteger(POSITION_MAGIC);
      req.type_filling = m_acp.FillingType();

      if(!OrderSend(req, res) || (res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_DONE_PARTIAL))
        {
         reason = StringFormat("close failed %I64u %s", res.retcode, res.comment);
         return false;
        }
      return true;
     }

   //--- delete a stale pending entry ------------------------------
   bool              DeletePending(const ulong orderTicket)
     {
      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      ZeroMemory(res);
      req.action = TRADE_ACTION_REMOVE;
      req.order  = orderTicket;
      return (OrderSend(req, res) && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED));
     }

   //--- emergency flatten: our positions only --------------------
   void              EmergencyCloseAll()
     {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong t = PositionGetTicket(i);
         if(t == 0)
            continue;
         if(!IsOurPosition(t))
            continue;
         string reason = "";
         Close(t, 0.0, reason);
         if(StringLen(reason) > 0)
            PrintFormat("[EXEC] emergency close %I64u: %s", t, reason);
        }
     }
  };

#endif // XAUA_EXECUTION_MQH
//+------------------------------------------------------------------+
