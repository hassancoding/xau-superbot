//+------------------------------------------------------------------+
//|                                                  SessionClock.mqh|
//|  UTC-defined sessions translated with TimeGMT(), so DST and      |
//|  broker server offsets never need to be hard-coded.              |
//+------------------------------------------------------------------+
#ifndef XAUA_SESSIONCLOCK_MQH
#define XAUA_SESSIONCLOCK_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"

class CXASessionClock
  {
private:
   CXAConfig        *m_cfg;

   double            HourOf(const datetime t) const
     {
      MqlDateTime dt;
      TimeToStruct(t, dt);
      return (double)dt.hour + (double)dt.min / 60.0 + (double)dt.sec / 3600.0;
     }

public:
                     CXASessionClock() { m_cfg = NULL; }
   void              Bind(CXAConfig *cfg) { m_cfg = cfg; }

   //--- session classification from UTC clock ----------------------
   ENUM_XA_SESSION   Current(const datetime utcOverride = 0) const
     {
      if(m_cfg == NULL)
         return XA_SESS_CLOSED;

      datetime utc = (utcOverride == 0) ? TimeGMT() : utcOverride;
      MqlDateTime dt;
      TimeToStruct(utc, dt);

      if(dt.day_of_week == 0 || dt.day_of_week == 6)
         return XA_SESS_CLOSED;

      double h = HourOf(utc);
      if(h >= m_cfg.overlapStartHour && h < m_cfg.overlapEndHour)
         return XA_SESS_OVERLAP;
      if(h >= m_cfg.londonStartHour && h < m_cfg.overlapStartHour)
         return XA_SESS_LONDON;
      if(h >= m_cfg.overlapEndHour && h < m_cfg.nyEndHour)
         return XA_SESS_NY;
      if(h >= m_cfg.nyEndHour && h < 24.0)
         return XA_SESS_LATE_US;
      if(h >= m_cfg.asiaStartHour && h < m_cfg.londonStartHour)
         return XA_SESS_ASIA;
      return XA_SESS_CLOSED;
     }

   //--- session enabled in inputs --------------------------------
   bool              IsEnabled(const ENUM_XA_SESSION s) const
     {
      if(m_cfg == NULL)
         return false;
      switch(s)
        {
         case XA_SESS_ASIA:    return m_cfg.tradeAsia;
         case XA_SESS_LONDON:  return m_cfg.tradeLondon;
         case XA_SESS_OVERLAP: return m_cfg.tradeOverlap;
         case XA_SESS_NY:      return m_cfg.tradeNY;
         case XA_SESS_LATE_US: return m_cfg.tradeLateUS;
         default:              return false;
        }
     }

   bool              SessionHasTradeWindow() const
     {
      ENUM_XA_SESSION s = Current();
      if(s == XA_SESS_CLOSED || s == XA_SESS_ROLLOVER)
         return false;
      return IsEnabled(s);
     }

   //--- opening-range window: first N minutes of London/NY --------
   bool              InOpeningRange(const int rangeMinutes) const
     {
      if(m_cfg == NULL)
         return false;
      double h = HourOf(TimeGMT());
      double londonOpen = (double)m_cfg.londonStartHour;
      double nyOpen     = (double)m_cfg.overlapEndHour;
      double mins       = (double)rangeMinutes / 60.0;
      if(h >= londonOpen && h < londonOpen + mins)
         return true;
      if(h >= nyOpen && h < nyOpen + mins)
         return true;
      return false;
     }

   //--- minutes until next rollover (22:00 UTC default proxy) -----
   double            MinutesToRollover() const
     {
      if(m_cfg == NULL)
         return 0.0;
      double h = HourOf(TimeGMT());
      double roll = (double)m_cfg.nyEndHour;   // broker rollover proxy from inputs
      double diff = roll - h;
      if(diff <= 0.0)
         diff += 24.0;
      return diff * 60.0;
     }

   //--- explicit rollover block ------------------------------------
   bool              InRolloverBlock() const
     {
      if(m_cfg == NULL)
         return true;
      return (MinutesToRollover() <= (double)m_cfg.rolloverBlockMin);
     }

   //--- weekend proximity (flat before close) ---------------------
   bool              InWeekendCloseWindow() const
     {
      if(m_cfg == NULL)
         return true;
      MqlDateTime dt;
      TimeToStruct(TimeGMT(), dt);
      if(dt.day_of_week == 5)                       // Friday
        {
         double h = HourOf(TimeGMT());
         double fridayClose = (double)m_cfg.nyEndHour;    // last trading hour proxy
         double minsToClose = (fridayClose - h) * 60.0;
         if(minsToClose >= 0.0 && minsToClose <= (double)m_cfg.weekendCloseMinutes)
            return true;
        }
      if(dt.day_of_week == 6 || dt.day_of_week == 0)
         return true;
      return false;
     }

   bool              IsTradeableNow() const
     {
      ENUM_XA_SESSION s = Current();
      if(s == XA_SESS_CLOSED)
         return false;
      if(InRolloverBlock())
         return false;
      if(InWeekendCloseWindow())
         return false;
      return IsEnabled(s);
     }
  };

#endif // XAUA_SESSIONCLOCK_MQH
//+------------------------------------------------------------------+
