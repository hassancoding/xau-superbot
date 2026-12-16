//+------------------------------------------------------------------+
//|                                                   NewsEngine.mqh |
//|  Live MT5 economic calendar + offline CSV for the Strategy Tester.|
//|  Fail-closed on live when the calendar cannot be verified.        |
//|  Offline format (MQL5\Files\<InpOfflineCalendar>), ';' separated: |
//|    YYYY.MM.DD HH:MM;IMPORTANCE(1..3);EVENT NAME                    |
//|  Times are UTC.                                                   |
//+------------------------------------------------------------------+
#ifndef XAUA_NEWSENGINE_MQH
#define XAUA_NEWSENGINE_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"

struct SXAEvent
  {
   datetime time;
   int      importance;
   string   name;
  };

class CXANewsEngine
  {
private:
   CXAConfig   *m_cfg;
   SXAEvent     m_events[];
   datetime     m_lastLoad;
   bool         m_liveAvailable;
   bool         m_offlineLoaded;
   string       m_currency;

   bool              LoadOffline()
     {
      m_offlineLoaded = false;
      if(m_cfg == NULL)
         return false;
      int handle = FileOpen(m_cfg.offlineCalendar, FILE_READ | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ';');
      bool fromCommon = false;
      if(handle == INVALID_HANDLE)
        {
         //--- the strategy tester reads its own MQL5\Files, so the terminal-wide
         //--- Common\Files copy is the one that travels into every agent folder.
         handle = FileOpen(m_cfg.offlineCalendar,
                           FILE_READ | FILE_CSV | FILE_ANSI | FILE_SHARE_READ | FILE_COMMON, ';');
         fromCommon = (handle != INVALID_HANDLE);
        }
      if(handle == INVALID_HANDLE)
        {
         PrintFormat("[NEWS] offline calendar '%s' not found in MQL5\\Files or Common\\Files",
                     m_cfg.offlineCalendar);
         return false;
        }
      ArrayResize(m_events, 0);
      while(!FileIsEnding(handle))
        {
         string ts = FileReadString(handle);
         if(FileIsEnding(handle) && StringLen(ts) == 0)
            break;
         if(StringLen(ts) < 10)
            continue;
         string imp = FileReadString(handle);
         string name = FileReadString(handle);
         int importance = (int)StringToInteger(imp);
         datetime t = StringToTime(ts);
         if(t == 0)
            continue;
         int n = ArraySize(m_events);
         ArrayResize(m_events, n + 1);
         m_events[n].time = t;
         m_events[n].importance = importance;
         m_events[n].name = name;
        }
      FileClose(handle);
      m_offlineLoaded = true;
      PrintFormat("[NEWS] offline calendar loaded: %d events%s", ArraySize(m_events),
                  (fromCommon ? " (from Common\\Files)" : ""));
      return true;
     }

   bool              LoadLive()
     {
      m_liveAvailable = false;
      MqlCalendarValue values[];
      datetime from = TimeGMT() - 3600;
      datetime to   = TimeGMT() + 24 * 3600;
      int got = CalendarValueHistory(values, from, to, NULL, m_currency);
      if(got <= 0)
        {
         m_liveAvailable = false;
         return false;
        }

      ArrayResize(m_events, 0);
      for(int i = 0; i < got; i++)
        {
         MqlCalendarEvent ev;
         if(!CalendarEventById(values[i].event_id, ev))
            continue;
         if((int)ev.importance < m_cfg.newsMinImportance)
            continue;
         int n = ArraySize(m_events);
         ArrayResize(m_events, n + 1);
         m_events[n].time = values[i].time;
         m_events[n].importance = (int)ev.importance;
         m_events[n].name = ev.name;
        }
      m_liveAvailable = true;
      return true;
     }

public:
                     CXANewsEngine()
     {
      m_cfg = NULL;
      m_lastLoad = 0;
      m_liveAvailable = false;
      m_offlineLoaded = false;
      m_currency = "USD";
     }

   void              Bind(CXAConfig *cfg) { m_cfg = cfg; }

   bool              Init()
     {
      if(m_cfg == NULL)
         return false;
      bool tester = (bool)MQLInfoInteger(MQL_TESTER) || (bool)MQLInfoInteger(MQL_OPTIMIZATION);
      if(tester)
        {
         LoadOffline();
         return m_offlineLoaded;
        }
      if(!LoadLive())
        {
         Print("[NEWS] live calendar unavailable");
         LoadOffline();
        }
      return (m_liveAvailable || m_offlineLoaded);
     }

   void              Refresh()
     {
      if(m_cfg == NULL)
         return;
      if(TimeCurrent() - m_lastLoad < 900)
         return;
      m_lastLoad = TimeCurrent();
      bool tester = (bool)MQLInfoInteger(MQL_TESTER);
      if(!tester)
        {
         if(!LoadLive() && !m_offlineLoaded)
            LoadOffline();
        }
     }

   bool              DataAvailable() const { return (m_liveAvailable || m_offlineLoaded); }
   bool              LiveAvailable() const { return m_liveAvailable; }

   //--- blackout decision ----------------------------------------
   bool              InBlackout(string &reason)
     {
      reason = "";
      if(m_cfg == NULL || !m_cfg.blockNews)
         return false;

      datetime now = TimeGMT();
      for(int i = 0; i < ArraySize(m_events); i++)
        {
         //--- the offline file may carry every importance level, so the
         //--- configured floor must be applied here and not only at load time.
         if(m_events[i].importance < m_cfg.newsMinImportance)
            continue;
         long delta = (long)m_events[i].time - (long)now;
         if(delta >= -(long)m_cfg.newsAfterMin * 60 && delta <= (long)m_cfg.newsBeforeMin * 60)
           {
            reason = StringFormat("news '%s' at %s (imp %d)", m_events[i].name,
                                  TimeToString(m_events[i].time, TIME_DATE | TIME_MINUTES),
                                  m_events[i].importance);
            return true;
           }
        }
      return false;
     }

   //--- explicit post-news window (S7, deferred) ------------------
   bool              InPostNewsWindow()
     {
      if(m_cfg == NULL)
         return false;
      datetime now = TimeGMT();
      for(int i = 0; i < ArraySize(m_events); i++)
        {
         long delta = (long)now - (long)m_events[i].time;
         if(delta >= (long)m_cfg.newsAfterMin * 60 && delta <= (long)(m_cfg.newsAfterMin + 60) * 60)
            return true;
        }
      return false;
     }

   double            MinutesToNextEvent()
     {
      datetime now = TimeGMT();
      double best = 1e9;
      for(int i = 0; i < ArraySize(m_events); i++)
        {
         long delta = (long)m_events[i].time - (long)now;
         if(delta <= 0)
            continue;
         double mins = (double)delta / 60.0;
         if(mins < best)
            best = mins;
        }
      return best;
     }

   int               EventCount() const { return ArraySize(m_events); }
  };

#endif // XAUA_NEWSENGINE_MQH
//+------------------------------------------------------------------+
