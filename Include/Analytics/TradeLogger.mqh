//+------------------------------------------------------------------+
//|                                                  TradeLogger.mqh |
//|  L8 - telemetry. Every candidate (taken or rejected) is written  |
//|  so the research loop can label and audit it. Decisions only,    |
//|  never secrets or account numbers.                               |
//+------------------------------------------------------------------+
#ifndef XAUA_TRADELOGGER_MQH
#define XAUA_TRADELOGGER_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"

class CXATradeLogger
  {
private:
   CXAConfig   *m_cfg;
   int          m_candHandle;
   int          m_tradeHandle;
   string       m_symbol;
   string       m_candFile;
   string       m_tradeFile;
   bool         m_ready;

   bool              OpenAppend(const string name, int &handle, const string header)
     {
      handle = FileOpen(name, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_COMMON);
      if(handle == INVALID_HANDLE)
         return false;
      if(FileSize(handle) == 0)
        {
         FileWrite(handle, header);
         FileFlush(handle);
        }
      FileSeek(handle, 0, SEEK_END);
      return true;
     }

public:
                     CXATradeLogger()
     {
      m_cfg = NULL;
      m_candHandle = INVALID_HANDLE;
      m_tradeHandle = INVALID_HANDLE;
      m_symbol = "";
      m_candFile = "";
      m_tradeFile = "";
      m_ready = false;
     }

   bool              Init(CXAConfig *cfg, string &reason)
     {
      reason = "";
      m_cfg = cfg;
      m_symbol = Symbol();
      m_candFile  = cfg.logPrefix + "candidates.csv";
      m_tradeFile = cfg.logPrefix + "trades.csv";

      if(cfg.logCandidates)
        {
         if(!OpenAppend(m_candFile, m_candHandle,
                        "time;strategy;cell;decision;reject;direction;entry;stop;tp1;tp2;tp3;rr;score;"
                        "s_struct;s_liq;s_mom;s_loc;s_exec;costR;aiProb;regime;session;spread_pts;note"))
           {
            reason = "cannot open candidate log";
            return false;
           }
        }
      if(cfg.logTrades)
        {
         if(!OpenAppend(m_tradeFile, m_tradeHandle,
                        "time;ticket;strategy;direction;volume;entry;stop;tp;profit;equity;note"))
           {
            reason = "cannot open trade log";
            return false;
           }
        }
      m_ready = true;
      return true;
     }

   void              Deinit()
     {
      if(m_candHandle != INVALID_HANDLE)
        {
         FileClose(m_candHandle);
         m_candHandle = INVALID_HANDLE;
        }
      if(m_tradeHandle != INVALID_HANDLE)
        {
         FileClose(m_tradeHandle);
         m_tradeHandle = INVALID_HANDLE;
        }
      m_ready = false;
     }

   void              LogCandidate(const SXASetup &s, const string cell, const string decision,
                                  const ENUM_XA_REJECT reject, const string note)
     {
      if(m_cfg != NULL && m_cfg.verbose)
         PrintFormat("[CAND] %s %s %s score=%.1f rr=%.2f costR=%.3f rej=%s %s",
                     XA_StrategyToString(s.strategy), cell, decision, s.score, s.rr, s.costR,
                     XA_RejectToString(reject), note);
      if(!m_ready || m_cfg == NULL || !m_cfg.logCandidates || m_candHandle == INVALID_HANDLE)
         return;
      string line = StringFormat("%s;%s;%s;%s;%s;%s;%.5f;%.5f;%.5f;%.5f;%.5f;%.2f;%.1f;"
                                 "%.1f;%.1f;%.1f;%.1f;%.1f;%.3f;%.3f;%s;%s;%.1f;%s",
                                 TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
                                 XA_StrategyToString(s.strategy), cell, decision,
                                 XA_RejectToString(reject), XA_DirToString(s.direction),
                                 s.entry, s.stop, s.tp1, s.tp2, s.tp3, s.rr, s.score,
                                 s.scoreStructure, s.scoreLiquidity, s.scoreMomentum,
                                 s.scoreLocation, s.scoreExecution, s.costR, s.aiProbability,
                                 XA_RegimeToString(s.regime), XA_SessionToString(s.session),
                                 XA_SpreadPoints(m_symbol), note);
      FileWrite(m_candHandle, line);
      FileFlush(m_candHandle);
     }

   void              LogTrade(const ulong ticket, const string strategy, const string direction,
                              const double volume, const double entry, const double stop,
                              const double tp, const double profit, const string note)
     {
      if(!m_ready || m_cfg == NULL || !m_cfg.logTrades || m_tradeHandle == INVALID_HANDLE)
         return;
      string line = StringFormat("%s;%I64u;%s;%s;%.2f;%.5f;%.5f;%.5f;%.2f;%.2f;%s",
                                 TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
                                 ticket, strategy, direction, volume, entry, stop, tp, profit,
                                 AccountInfoDouble(ACCOUNT_EQUITY), note);
      FileWrite(m_tradeHandle, line);
      FileFlush(m_tradeHandle);
     }
  };

//--- lightweight performance accumulator for the panel ------------
class CXAPerformance
  {
private:
   int      m_trades;
   int      m_wins;
   int      m_losses;
   double   m_grossProfit;
   double   m_grossLoss;
   double   m_sumR;
   double   m_bestTrade;
   double   m_worstTrade;

public:
                     CXAPerformance()
     {
      m_trades = 0; m_wins = 0; m_losses = 0;
      m_grossProfit = 0.0; m_grossLoss = 0.0; m_sumR = 0.0;
      m_bestTrade = 0.0; m_worstTrade = 0.0;
     }

   void              Add(const double profit, const double rMultiple)
     {
      m_trades++;
      if(profit >= 0.0)
        {
         m_wins++;
         m_grossProfit += profit;
        }
      else
        {
         m_losses++;
         m_grossLoss += -profit;
        }
      m_sumR += rMultiple;
      if(profit > m_bestTrade)
         m_bestTrade = profit;
      if(profit < m_worstTrade)
         m_worstTrade = profit;
     }

   int               Trades() const { return m_trades; }
   int               Wins() const { return m_wins; }
   int               Losses() const { return m_losses; }
   double            WinRate() const { return (m_trades > 0) ? 100.0 * (double)m_wins / (double)m_trades : 0.0; }
   double            ProfitFactor() const { return (m_grossLoss > 0.0) ? m_grossProfit / m_grossLoss : 0.0; }
   double            ExpectancyR() const { return (m_trades > 0) ? m_sumR / (double)m_trades : 0.0; }
   double            NetProfit() const { return m_grossProfit - m_grossLoss; }
   double            BestTrade() const { return m_bestTrade; }
   double            WorstTrade() const { return m_worstTrade; }
  };

#endif // XAUA_TRADELOGGER_MQH
//+------------------------------------------------------------------+
