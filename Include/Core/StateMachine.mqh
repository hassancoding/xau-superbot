//+------------------------------------------------------------------+
//|                                                 StateMachine.mqh |
//|  Explicit lifecycle: IDLE -> SCANNING -> ... -> COOLDOWN, with   |
//|  EMERGENCY_STOP / TRADING_DISABLED reachable from any state.     |
//+------------------------------------------------------------------+
#ifndef XAUA_STATEMACHINE_MQH
#define XAUA_STATEMACHINE_MQH

#include "Defs.mqh"

class CXAStateMachine
  {
private:
   ENUM_XA_STATE     m_state;
   datetime          m_since;
   string            m_reason;
   bool              m_disabled;   // latched: requires human reset
   bool              m_emergency;  // latched: requires human reset
   long              m_transitions;

public:
                     CXAStateMachine() { Reset(); }

   void              Reset()
     {
      m_state       = XA_STATE_IDLE;
      m_since       = TimeCurrent();
      m_reason      = "init";
      m_disabled    = false;
      m_emergency   = false;
      m_transitions = 0;
     }

   ENUM_XA_STATE     State()      const { return m_state; }
   datetime          Since()      const { return m_since; }
   string            Reason()     const { return m_reason; }
   bool              IsDisabled() const { return m_disabled; }
   bool              IsEmergency()const { return m_emergency; }

   bool              IsTradingState() const
     {
      if(m_disabled || m_emergency)
         return false;
      return (m_state == XA_STATE_IDLE || m_state == XA_STATE_SCANNING ||
              m_state == XA_STATE_SETUP_DETECTED || m_state == XA_STATE_WAITING_CONFIRMATION);
     }

   //--- normal transition; silent when unchanged -------------------
   void              Transition(const ENUM_XA_STATE next, const string reason)
     {
      if(next == m_state)
         return;
      ENUM_XA_STATE previous = m_state;
      m_state = next;
      m_since = TimeCurrent();
      m_reason = reason;
      m_transitions++;
      PrintFormat("[STATE] %s -> %s (%s)", XA_StateToString(previous), XA_StateToString(m_state), reason);
     }

   //--- latched states; human reset required -----------------------
   void              Disable(const string reason)
     {
      if(!m_disabled)
         PrintFormat("[STATE] TRADING_DISABLED latched: %s", reason);
      m_disabled = true;
      m_emergency = false;
      m_state = XA_STATE_TRADING_DISABLED;
      m_since = TimeCurrent();
      m_reason = reason;
      m_transitions++;
     }

   void              EmergencyStop(const string reason)
     {
      if(!m_emergency)
         PrintFormat("[STATE] EMERGENCY_STOP latched: %s", reason);
      m_emergency = true;
      m_state = XA_STATE_EMERGENCY_STOP;
      m_since = TimeCurrent();
      m_reason = reason;
      m_transitions++;
     }

   //--- only a human (input change + restart) clears latches -------
   void              HumanReset()
     {
      m_disabled = false;
      m_emergency = false;
      m_reason = "human reset";
      m_state = XA_STATE_SCANNING;
      m_since = TimeCurrent();
     }

   long              TransitionCount() const { return m_transitions; }
  };

#endif // XAUA_STATEMACHINE_MQH
//+------------------------------------------------------------------+
