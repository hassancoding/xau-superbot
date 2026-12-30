//+------------------------------------------------------------------+
//| Telegram alert notifier - alerts only, no trading authority      |
//+------------------------------------------------------------------+
#ifndef XAUA_TELEGRAM_NOTIFIER_MQH
#define XAUA_TELEGRAM_NOTIFIER_MQH

class CXATelegramNotifier
  {
private:
   bool     m_enabled;
   string   m_token;
   string   m_chatId;
   string   m_baseUrl;
   datetime m_lastSend;

   string JsonEscape(const string text)
     {
      string out=text;
      StringReplace(out,"\\","\\\\");
      StringReplace(out,"\"","\\\"");
      StringReplace(out,"\r","\\r");
      StringReplace(out,"\n","\\n");
      return out;
     }

public:
                     CXATelegramNotifier()
     {
      m_enabled=false;
      m_token="";
      m_chatId="";
      m_baseUrl="https://api.telegram.org";
      m_lastSend=0;
     }

   bool              Init(const bool enabled,const string token,const string chatId,
                          const string baseUrl,string &reason)
     {
      reason="";
      m_enabled=enabled;
      m_token=token;
      m_chatId=chatId;
      m_baseUrl=baseUrl;
      if(!m_enabled)
         return true;
      if(StringLen(m_token)<20)
        { reason="Telegram bot token is missing or too short"; return false; }
      if(StringLen(m_chatId)==0)
        { reason="Telegram chat ID is missing"; return false; }
      if(StringFind(m_baseUrl,"https://")!=0)
        { reason="Telegram base URL must use HTTPS"; return false; }
      return true;
     }

   bool              Send(const string text)
     {
      if(!m_enabled)
         return true;
      if(TimeCurrent()-m_lastSend<2)
         return true;
      m_lastSend=TimeCurrent();

      string url=m_baseUrl+"/bot"+m_token+"/sendMessage";
      string body=StringFormat("{\"chat_id\":\"%s\",\"text\":\"%s\",\"disable_web_page_preview\":true}",
                               JsonEscape(m_chatId),JsonEscape(text));
      string headers="Content-Type: application/json\r\n";
      char post[];
      char result[];
      string resultHeaders;
      StringToCharArray(body,post,0,WHOLE_ARRAY,CP_UTF8);
      if(ArraySize(post)>0 && post[ArraySize(post)-1]==0)
         ArrayResize(post,ArraySize(post)-1);
      int status=WebRequest("POST",url,headers,5000,post,result,resultHeaders);
      if(status<200 || status>=300)
        {
         PrintFormat("[TELEGRAM] send failed: HTTP %d",status);
         return false;
        }
      return true;
     }
  };

#endif
