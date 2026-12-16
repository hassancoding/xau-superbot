//+------------------------------------------------------------------+
//|                                                ChartVisuals.mqh  |
//|  L8b - the drawing layer.                                        |
//|                                                                  |
//|  Everything drawn here is derived from the SAME objects the      |
//|  strategies trade from: the structure engine's confirmed swings, |
//|  its liquidity map, its round-number grid and the live setup.    |
//|  Nothing is recomputed with a second, private detector, so the   |
//|  chart can never disagree with the decision engine.              |
//|                                                                  |
//|  Rules that keep this layer harmless:                            |
//|   - every object lives under XAUA_VIS_PREFIX and is deleted by   |
//|     this class only; user objects are never touched;             |
//|   - no drawing inside the Strategy Tester (no chart there, and   |
//|     object churn would distort a replay);                        |
//|   - heavy redraws are gated on a new M5 bar or a new candidate,  |
//|     never on every tick;                                         |
//|   - the layer is read-only: it never sends an order and never    |
//|     changes a level the engine uses.                             |
//+------------------------------------------------------------------+
#ifndef XAUA_CHARTVISUALS_MQH
#define XAUA_CHARTVISUALS_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"
#include "../Context/RegimeClassifier.mqh"
#include "../Structure/StructureEngine.mqh"

class CXAChartVisuals
  {
private:
   CXAConfig          *m_cfg;
   CXAStructureEngine *m_m5;
   CXAStructureEngine *m_m1;
   string              m_symbol;
   long                m_chart;
   bool                m_enabled;
   bool                m_indicatorsAdded;
   int                 m_hEmaFast;
   int                 m_hEmaSlow;
   int                 m_hAtr;
   int                 m_hRsi;
   datetime            m_lastHeavy;
   datetime            m_lastSetupTime;
   bool                m_hadSetup;
   int                 m_drawnLevels;
   string              m_lastError;

   //--- name + lifecycle helpers ----------------------------------
   string            Vis(const string tag) const { return XAUA_VIS_PREFIX + tag; }

   void              Del(const string tag)
     {
      string n = Vis(tag);
      if(ObjectFind(m_chart, n) >= 0)
         ObjectDelete(m_chart, n);
     }

   void              Common(const string name, const color clr, const int width,
                            const ENUM_LINE_STYLE style, const bool back)
     {
      ObjectSetInteger(m_chart, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(m_chart, name, OBJPROP_WIDTH, width);
      ObjectSetInteger(m_chart, name, OBJPROP_STYLE, style);
      ObjectSetInteger(m_chart, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart, name, OBJPROP_SELECTED, false);
      ObjectSetInteger(m_chart, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(m_chart, name, OBJPROP_BACK, back);
     }

   //--- one horizontal level --------------------------------------
   void              HLine(const string tag, const double price, const color clr,
                           const int width, const ENUM_LINE_STYLE style, const string text)
     {
      if(price <= 0.0)
        {
         Del(tag);
         return;
        }
      string n = Vis(tag);
      if(ObjectFind(m_chart, n) < 0)
         ObjectCreate(m_chart, n, OBJ_HLINE, 0, 0, price);
      else
         ObjectMove(m_chart, n, 0, 0, price);
      Common(n, clr, width, style, true);
      ObjectSetString(m_chart, n, OBJPROP_TEXT, text);
     }

   //--- one trend line (ray optional) -----------------------------
   void              Trend(const string tag, const datetime t1, const double p1,
                           const datetime t2, const double p2, const color clr,
                           const int width, const ENUM_LINE_STYLE style, const bool ray)
     {
      if(t1 <= 0 || t2 <= 0 || p1 <= 0.0 || p2 <= 0.0)
        {
         Del(tag);
         return;
        }
      string n = Vis(tag);
      if(ObjectFind(m_chart, n) < 0)
         ObjectCreate(m_chart, n, OBJ_TREND, 0, t1, p1, t2, p2);
      else
        {
         ObjectMove(m_chart, n, 0, t1, p1);
         ObjectMove(m_chart, n, 1, t2, p2);
        }
      Common(n, clr, width, style, false);
      ObjectSetInteger(m_chart, n, OBJPROP_RAY_RIGHT, ray);
      ObjectSetInteger(m_chart, n, OBJPROP_RAY_LEFT, false);
     }

   //--- one zone rectangle ----------------------------------------
   void              Rect(const string tag, const datetime t1, const double p1,
                          const datetime t2, const double p2, const color clr,
                          const bool fill, const ENUM_LINE_STYLE style)
     {
      if(t1 <= 0 || t2 <= 0 || p1 <= 0.0 || p2 <= 0.0)
        {
         Del(tag);
         return;
        }
      string n = Vis(tag);
      if(ObjectFind(m_chart, n) < 0)
         ObjectCreate(m_chart, n, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
      else
        {
         ObjectMove(m_chart, n, 0, t1, p1);
         ObjectMove(m_chart, n, 1, t2, p2);
        }
      Common(n, clr, 1, style, true);
      ObjectSetInteger(m_chart, n, OBJPROP_FILL, fill);
     }

   //--- one anchored text label -----------------------------------
   void              Label(const string tag, const datetime t, const double price,
                           const string text, const color clr, const int size)
     {
      if(t <= 0 || price <= 0.0)
        {
         Del(tag);
         return;
        }
      string n = Vis(tag);
      if(ObjectFind(m_chart, n) < 0)
         ObjectCreate(m_chart, n, OBJ_TEXT, 0, t, price);
      else
         ObjectMove(m_chart, n, 0, t, price);
      ObjectSetString(m_chart, n, OBJPROP_TEXT, text);
      ObjectSetInteger(m_chart, n, OBJPROP_COLOR, clr);
      ObjectSetInteger(m_chart, n, OBJPROP_FONTSIZE, size);
      ObjectSetInteger(m_chart, n, OBJPROP_ANCHOR, ANCHOR_LEFT);
      ObjectSetInteger(m_chart, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart, n, OBJPROP_HIDDEN, true);
      ObjectSetInteger(m_chart, n, OBJPROP_BACK, false);
     }

   //--- one arrow marker ------------------------------------------
   void              Mark(const string tag, const datetime t, const double price,
                          const int code, const color clr, const string text)
     {
      if(t <= 0 || price <= 0.0)
        {
         Del(tag);
         return;
        }
      string n = Vis(tag);
      if(ObjectFind(m_chart, n) < 0)
         ObjectCreate(m_chart, n, OBJ_ARROW, 0, t, price);
      else
         ObjectMove(m_chart, n, 0, t, price);
      ObjectSetInteger(m_chart, n, OBJPROP_ARROWCODE, code);
      ObjectSetInteger(m_chart, n, OBJPROP_COLOR, clr);
      ObjectSetInteger(m_chart, n, OBJPROP_WIDTH, 1);
      ObjectSetInteger(m_chart, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart, n, OBJPROP_HIDDEN, true);
      ObjectSetString(m_chart, n, OBJPROP_TEXT, text);
     }

   //--- indicator attachment (live terminal only) ------------------
   void              AddIndicators()
     {
      if(!m_cfg.addIndicators || m_indicatorsAdded)
         return;

      m_hEmaFast = iMA(m_symbol, PERIOD_CURRENT, m_cfg.emaFastPeriod, 0, MODE_EMA, PRICE_CLOSE);
      m_hEmaSlow = iMA(m_symbol, PERIOD_CURRENT, m_cfg.emaSlowPeriod, 0, MODE_EMA, PRICE_CLOSE);
      m_hAtr     = iATR(m_symbol, PERIOD_CURRENT, m_cfg.atrPeriod);
      m_hRsi     = iRSI(m_symbol, PERIOD_CURRENT, m_cfg.rsiPeriod, PRICE_CLOSE);

      if(m_hEmaFast == INVALID_HANDLE || m_hEmaSlow == INVALID_HANDLE ||
         m_hAtr == INVALID_HANDLE || m_hRsi == INVALID_HANDLE)
        {
         m_lastError = StringFormat("indicator handle failed (ema %d/%d atr %d rsi %d)",
                                    m_hEmaFast, m_hEmaSlow, m_hAtr, m_hRsi);
         PrintFormat("[VISUALS] %s - drawing layer continues without indicators", m_lastError);
         return;
        }

      //--- trend context on the price window ----------------------
      if(!ChartIndicatorAdd(m_chart, 0, m_hEmaFast))
         PrintFormat("[VISUALS] EMA%d could not be attached (error %d)", m_cfg.emaFastPeriod, GetLastError());
      if(!ChartIndicatorAdd(m_chart, 0, m_hEmaSlow))
         PrintFormat("[VISUALS] EMA%d could not be attached (error %d)", m_cfg.emaSlowPeriod, GetLastError());

      //--- ATR + RSI share one new subwindow ----------------------
      int win = (int)ChartGetInteger(m_chart, CHART_WINDOWS_TOTAL);
      if(!ChartIndicatorAdd(m_chart, win, m_hAtr))
         PrintFormat("[VISUALS] ATR could not be attached (error %d)", GetLastError());
      if(!ChartIndicatorAdd(m_chart, win, m_hRsi))
         PrintFormat("[VISUALS] RSI could not be attached (error %d)", GetLastError());

      m_indicatorsAdded = true;
      PrintFormat("[VISUALS] indicators attached: EMA%d + EMA%d (price), ATR%d + RSI%d (subwindow %d)",
                  m_cfg.emaFastPeriod, m_cfg.emaSlowPeriod, m_cfg.atrPeriod, m_cfg.rsiPeriod, win);
     }

   void              ReleaseIndicators()
     {
      if(!m_indicatorsAdded)
         return;
      //--- ChartIndicatorAdd() gives the chart its own copy of each plot, so
      //--- detaching is not required on deinit: the operator asked for the
      //--- indicators to be visible, and they stay visible. Only our handles
      //--- are released here. Deleting plots by name would risk removing an
      //--- indicator the user added manually, which this layer must never do.
      if(m_hEmaFast != INVALID_HANDLE) IndicatorRelease(m_hEmaFast);
      if(m_hEmaSlow != INVALID_HANDLE) IndicatorRelease(m_hEmaSlow);
      if(m_hAtr     != INVALID_HANDLE) IndicatorRelease(m_hAtr);
      if(m_hRsi     != INVALID_HANDLE) IndicatorRelease(m_hRsi);
      m_hEmaFast = m_hEmaSlow = m_hAtr = m_hRsi = INVALID_HANDLE;
      m_indicatorsAdded = false;
     }

   //--- swing trend lines + dealing range -------------------------
   void              DrawStructure()
     {
      if(m_m5 == NULL)
         return;

      SXASwingPoint h0, h1, l0, l1;
      bool haveH = (m_m5.SwingHighAt(0, h0) && m_m5.SwingHighAt(1, h1));
      bool haveL = (m_m5.SwingLowAt(0, l0)  && m_m5.SwingLowAt(1, l1));

      if(m_cfg.drawTrendLines && haveH)
         Trend("res", h1.time, h1.price, h0.time, h0.price, m_cfg.visBearColor, 1, STYLE_SOLID, true);
      else
         Del("res");

      if(m_cfg.drawTrendLines && haveL)
         Trend("sup", l1.time, l1.price, l0.time, l0.price, m_cfg.visBullColor, 1, STYLE_SOLID, true);
      else
         Del("sup");

      //--- dealing range: newest swing high to newest swing low ----
      if(m_cfg.drawZones && haveH && haveL && h0.price > l0.price)
        {
         datetime t1 = (h0.time < l0.time) ? h0.time : l0.time;
         datetime t2 = TimeCurrent() + PeriodSeconds(PERIOD_CURRENT) * 8;
         Rect("range", t1, h0.price, t2, l0.price, m_cfg.visZoneColor, false, STYLE_DOT);
         double mid = 0.5 * (h0.price + l0.price);
         HLine("rangemid", mid, m_cfg.visZoneColor, 1, STYLE_DOT, "dealing range 50%");
        }
      else
        {
         Del("range");
         Del("rangemid");
        }

      //--- structural bias, as text on the right edge --------------
      ENUM_XA_DIR bias = m_m5.Bias();
      if(bias != XA_DIR_NONE)
        {
         datetime tb = TimeCurrent() + PeriodSeconds(PERIOD_CURRENT) * 10;
         double pb = (bias == XA_DIR_BUY) ? m_m5.LastSwingLow(0) : m_m5.LastSwingHigh(0);
         Label("bias", tb, pb,
               StringFormat("structure bias: %s", XA_DirToString(bias)),
               (bias == XA_DIR_BUY) ? m_cfg.visBullColor : m_cfg.visBearColor, 8);
        }
      else
         Del("bias");
     }

   //--- support / resistance zones from the liquidity map ----------
   void              DrawZones()
     {
      if(!m_cfg.drawZones || m_m5 == NULL)
        {
         for(int k = 0; k < m_drawnLevels; k++)
            Del("zone" + IntegerToString(k));
         m_drawnLevels = 0;
         return;
        }

      int total = m_m5.LiquidityCount();
      if(total <= 0)
         return;

      double atr = m_m5.Atr();
      double halfWidth = (atr > 0.0) ? atr * 0.22 : 0.0;
      double price = (SymbolInfoDouble(m_symbol, SYMBOL_BID) > 0.0)
                     ? SymbolInfoDouble(m_symbol, SYMBOL_BID) : 0.0;
      if(price <= 0.0 || halfWidth <= 0.0)
         return;

      //--- keep the strongest levels within +/- 4 ATR of price ------
      double reach = atr * 4.0;
      int drawn = 0;
      datetime tRight = TimeCurrent() + PeriodSeconds(PERIOD_CURRENT) * 8;

      for(int i = 0; i < total && drawn < m_cfg.visualLevels; i++)
        {
         SXALiquidityLevel lv;
         if(!m_m5.LiquidityAt(i, lv))
            continue;
         if(lv.price <= 0.0 || lv.strength < 0.35)
            continue;
         if(MathAbs(lv.price - price) > reach)
            continue;

         datetime tLeft = (lv.time > 0) ? lv.time : TimeCurrent() - PeriodSeconds(PERIOD_CURRENT) * 60;
         string tag = "zone" + IntegerToString(drawn);
         color clr = (lv.price < price) ? m_cfg.visBullColor : m_cfg.visBearColor;
         Rect(tag, tLeft, lv.price + halfWidth, tRight, lv.price - halfWidth, clr, false, STYLE_SOLID);
         Label(tag + "t", tRight, lv.price + halfWidth,
               StringFormat("%s (%.2f)", lv.label, lv.strength), clr, 7);
         drawn++;
        }
      for(int k = drawn; k < m_drawnLevels; k++)
        {
         Del("zone" + IntegerToString(k));
         Del("zone" + IntegerToString(k) + "t");
        }
      m_drawnLevels = drawn;
     }

   //--- key levels: previous day, session, round numbers -----------
   void              DrawLevels()
     {
      if(!m_cfg.drawLevels || m_m5 == NULL)
        {
         Del("pdh"); Del("pdl"); Del("r1"); Del("r2"); Del("s1"); Del("s2");
         return;
        }

      HLine("pdh", m_m5.PrevDayHigh(), m_cfg.visBearColor, 1, STYLE_DASH, "PDH");
      HLine("pdl", m_m5.PrevDayLow(),  m_cfg.visBullColor, 1, STYLE_DASH, "PDL");

      double price = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double step  = m_m5.RoundNumberStep();
      if(price <= 0.0 || step <= 0.0)
        {
         Del("r1"); Del("r2"); Del("s1"); Del("s2");
         return;
        }
      double base = MathFloor(price / step) * step;
      HLine("s1", base,         m_cfg.visZoneColor, 1, STYLE_DOT, "round");
      HLine("s2", base - step,  m_cfg.visZoneColor, 1, STYLE_DOT, "round");
      HLine("r1", base + step,  m_cfg.visZoneColor, 1, STYLE_DOT, "round");
      HLine("r2", base + 2.0 * step, m_cfg.visZoneColor, 1, STYLE_DOT, "round");
     }

   //--- BOS / sweep markers ---------------------------------------
   void              DrawMarks()
     {
      if(!m_cfg.drawStructureMarks || m_m5 == NULL)
        {
         Del("bos"); Del("swp"); Del("mss");
         return;
        }

      double level = 0.0;
      int    barsAgo = -1;

      if(m_m5.BOS(XA_DIR_BUY, level, barsAgo) && barsAgo >= 0)
         Mark("bos", BarTime(barsAgo), level, 233, m_cfg.visBullColor, "BOS up");
      else if(m_m5.BOS(XA_DIR_SELL, level, barsAgo) && barsAgo >= 0)
         Mark("bos", BarTime(barsAgo), level, 234, m_cfg.visBearColor, "BOS down");
      else
         Del("bos");

      double depth = 0.0;
      int    sweepBar = -1;
      if(m_m5.Sweep(XA_DIR_BUY, level, sweepBar, depth) && sweepBar >= 0)
         Mark("swp", BarTime(sweepBar), level, 241, m_cfg.visBullColor, "sweep low");
      else if(m_m5.Sweep(XA_DIR_SELL, level, sweepBar, depth) && sweepBar >= 0)
         Mark("swp", BarTime(sweepBar), level, 242, m_cfg.visBearColor, "sweep high");
      else
         Del("swp");
     }

   datetime          BarTime(const int seriesIndex) const
     {
      if(seriesIndex < 0)
         return 0;
      datetime t[];
      ArraySetAsSeries(t, true);
      if(CopyTime(m_symbol, PERIOD_CURRENT, 0, seriesIndex + 1, t) <= seriesIndex)
         return 0;
      return t[seriesIndex];
     }

   //--- the live setup: entry, stop and the three targets ----------
   void              DrawSetup(const SXASetup &candidate, const bool hasCandidate)
     {
      if(!m_cfg.drawSetupProjection || !hasCandidate || !candidate.valid)
        {
         Del("e"); Del("sl"); Del("t1"); Del("t2"); Del("t3");
         Del("box"); Del("etext");
         m_hadSetup = false;
         return;
        }

      bool bull = (candidate.direction == XA_DIR_BUY);
      color clr = bull ? m_cfg.visBullColor : m_cfg.visBearColor;
      datetime tRight = TimeCurrent() + PeriodSeconds(PERIOD_CURRENT) * 12;
      datetime tLeft  = (candidate.setupTime > 0) ? candidate.setupTime
                       : TimeCurrent() - PeriodSeconds(PERIOD_CURRENT) * 6;

      HLine("e",  candidate.entry, m_cfg.visSetupColor, 2, STYLE_SOLID,
            StringFormat("ENTRY %s", DoubleToString(candidate.entry, _Digits)));
      HLine("sl", candidate.stop,  m_cfg.visBearColor, 2, STYLE_SOLID,
            StringFormat("SL %s", DoubleToString(candidate.stop, _Digits)));
      HLine("t1", candidate.tp1, clr, 1, STYLE_DASH,
            StringFormat("TP1 %s", DoubleToString(candidate.tp1, _Digits)));
      HLine("t2", candidate.tp2, clr, 1, STYLE_DOT,
            StringFormat("TP2 %s", DoubleToString(candidate.tp2, _Digits)));
      HLine("t3", candidate.tp3, clr, 1, STYLE_DOT,
            StringFormat("TP3 %s", DoubleToString(candidate.tp3, _Digits)));

      //--- reward box: entry -> TP1, tinted by direction -----------
      if(candidate.tp1 > 0.0)
         Rect("box", tLeft, candidate.tp1, tRight, candidate.entry, clr, false, STYLE_SOLID);

      Label("etext", tRight, candidate.entry,
            StringFormat("%s %s  score %.1f  rr %.2f  risk %.2f%%%s",
                         XA_StrategyToString(candidate.strategy),
                         XA_DirToString(candidate.direction),
                         candidate.score, candidate.rr,
                         candidate.riskPercentUsed,
                         candidate.considered ? "  [considered]" : ""),
            clr, 8);
      m_hadSetup = true;
     }

   //--- legend so the layer explains itself ------------------------
   void              DrawLegend()
     {
      string txt = StringFormat("%s | EMA%d/%d | zones +/-0.22 ATR | %s",
                                XAUA_VERSION, m_cfg.emaFastPeriod, m_cfg.emaSlowPeriod,
                                m_cfg.drawStructureMarks ? "BOS/sweep marked" : "marks off");
      Label("legend", TimeCurrent() + PeriodSeconds(PERIOD_CURRENT) * 12,
            SymbolInfoDouble(m_symbol, SYMBOL_BID), txt, clrSilver, 7);
     }

public:
                     CXAChartVisuals()
     {
      m_cfg = NULL; m_m5 = NULL; m_m1 = NULL;
      m_symbol = ""; m_chart = 0;
      m_enabled = false; m_indicatorsAdded = false;
      m_hEmaFast = m_hEmaSlow = m_hAtr = m_hRsi = INVALID_HANDLE;
      m_lastHeavy = 0; m_lastSetupTime = 0; m_hadSetup = false;
      m_drawnLevels = 0; m_lastError = "";
     }

   void              Bind(CXAConfig *cfg, CXAStructureEngine *m5, CXAStructureEngine *m1,
                          const string symbol)
     {
      m_cfg = cfg;
      m_m5 = m5;
      m_m1 = m1;
      m_symbol = symbol;
     }

   bool              Enabled() const { return m_enabled; }
   string            LastError() const { return m_lastError; }

   //--- OnInit -----------------------------------------------------
   bool              Init()
     {
      m_enabled = false;
      if(m_cfg == NULL || !m_cfg.drawVisuals)
         return false;
      //--- the tester has no interactive chart: drawing there would only
      //--- burn CPU and add non-deterministic object churn to a replay.
      if((bool)MQLInfoInteger(MQL_TESTER))
        {
         m_lastError = "tester: drawing layer disabled";
         return false;
        }
      m_chart = ChartID();
      if(m_chart <= 0)
        {
         m_lastError = "no chart id";
         return false;
        }
      if(StringCompare(ChartSymbol(m_chart), m_symbol, false) != 0)
        {
         m_lastError = StringFormat("chart symbol %s differs from trading symbol %s",
                                    ChartSymbol(m_chart), m_symbol);
         PrintFormat("[VISUALS] %s - layer disabled", m_lastError);
         return false;
        }

      m_enabled = true;
      AddIndicators();
      PrintFormat("[VISUALS] layer ready on %s %s | levels %d | swings %d bars",
                  m_symbol, EnumToString((ENUM_TIMEFRAMES)ChartPeriod(m_chart)),
                  m_cfg.visualLevels, m_cfg.visualSwingBars);
      return true;
     }

   //--- OnTick: cheap call, internally rate-limited ----------------
   void              Update(const SXASetup &candidate, const bool hasCandidate,
                            const SXARegimeInfo &regime)
     {
      if(!m_enabled || m_m5 == NULL)
         return;

      datetime barTime = iTime(m_symbol, PERIOD_CURRENT, 0);
      bool newBar = (barTime != m_lastHeavy && barTime > 0);
      bool newSetup = (candidate.setupTime != m_lastSetupTime) || (m_hadSetup != hasCandidate);

      if(!newBar && !newSetup)
         return;

      if(newBar)
        {
         m_lastHeavy = barTime;
         DrawStructure();
         DrawZones();
         DrawLevels();
         DrawMarks();
         DrawLegend();
        }

      if(newSetup)
        {
         m_lastSetupTime = candidate.setupTime;
         DrawSetup(candidate, hasCandidate);
        }
     }

   //--- OnDeinit: remove only what this layer created --------------
   void              Deinit()
     {
      if(m_chart <= 0)
         return;
      ReleaseIndicators();
      ObjectsDeleteAll(m_chart, XAUA_VIS_PREFIX);
      m_enabled = false;
     }
  };

#endif // XAUA_CHARTVISUALS_MQH
//+------------------------------------------------------------------+
