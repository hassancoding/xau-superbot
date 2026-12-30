//+------------------------------------------------------------------+
//|                                               ModelMonitor.mqh   |
//|  L4/L8 - online learning meta-filter + drift and calibration     |
//|  monitoring.                                                     |
//|                                                                  |
//|  Why: a static ONNX model cannot notice that the market changed.  |
//|  This module keeps a strictly online logistic model (incremental  |
//|  SGD, L2 regularised) trained ONLY on this EA's own closed        |
//|  trades, plus a PSI-style drift score over the feature stream.    |
//|                                                                  |
//|  Authority: VETO ONLY. It can reject a setup, never approve one   |
//|  that another gate rejected, never size a position, never touch   |
//|  a stop. Drift above the threshold forces the EA into shadow-only |
//|  operation (activity may only decrease).                         |
//+------------------------------------------------------------------+
#ifndef XAUA_MODELMONITOR_MQH
#define XAUA_MODELMONITOR_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"
#include "../AI/FeatureEngine.mqh"

#define XAUA_MON_MAX_OBS 600

struct SXAObservation
  {
   ulong    ticket;
   float    v[XAUA_FEATURE_COUNT];
   double   label;
   bool     labelled;
  };

class CXAModelMonitor
  {
private:
   CXAConfig      *m_cfg;
   double          m_w[XAUA_FEATURE_COUNT + 1];   // bias at [0]
   int             m_labelled;
   int             m_wins;        // labelled winners seen by the online model
   int             m_losses;      // labelled losers seen by the online model
   SXAObservation  m_obs[];
   bool            m_drift;
   double          m_driftScore;
   double          m_brier;
   double          m_brierSum;
   int             m_brierN;
   string          m_file;
   int             m_fileHandle;

   double            Sigmoid(const double z) const
     {
      if(z > 30.0)
         return 1.0;
      if(z < -30.0)
         return 0.0;
      return 1.0 / (1.0 + MathExp(-z));
     }

   double            Dot(const float &v[]) const
     {
      double z = m_w[0];
      for(int i = 0; i < XAUA_FEATURE_COUNT; i++)
         z += m_w[i + 1] * (double)v[i];
      return z;
     }

   //--- one SGD step on the logistic loss -------------------------
   void              TrainOne(const float &v[], const double label, const double lr)
     {
      double p = Sigmoid(Dot(v));
      double g = (p - label);
      m_w[0] -= lr * g;
      for(int i = 0; i < XAUA_FEATURE_COUNT; i++)
         m_w[i + 1] -= lr * (g * (double)v[i] + 0.001 * m_w[i + 1]);   // L2
     }

   int               FindObs(const ulong ticket) const
     {
      for(int i = 0; i < ArraySize(m_obs); i++)
         if(m_obs[i].ticket == ticket)
            return i;
      return -1;
     }

public:
                     CXAModelMonitor()
     {
      m_cfg = NULL;
      m_labelled = 0;
      m_wins = 0;
      m_losses = 0;
      m_drift = false;
      m_driftScore = 0.0;
      m_brier = 0.0;
      m_brierSum = 0.0;
      m_brierN = 0;
      m_file = "";
      m_fileHandle = INVALID_HANDLE;
      ArrayInitialize(m_w, 0.0);
     }

   void              Init(CXAConfig *cfg)
     {
      m_cfg = cfg;
      m_file = cfg.logPrefix + "observations.csv";
      m_fileHandle = INVALID_HANDLE;
      ArrayInitialize(m_w, 0.0);
      m_labelled = 0;
      m_wins = 0;
      m_losses = 0;
      ArrayResize(m_obs, 0);
      //--- A tester run must be reproducible: the previous run's rows are
      //--- still in MQL5\Files and, if loaded, make run N+1 depend on run N
      //--- (a stale warm start vetoed 438 candidates, see D-030).
      bool inTester = (bool)MQLInfoInteger(MQL_TESTER);
      bool warm = cfg.onlineWarmStart && (!inTester || cfg.testerWarmStart);
      if(!warm)
        {
         if(inTester && FileIsExist(m_file))
            FileDelete(m_file);
         PrintFormat("[MONITOR] cold start (warm start off%s): online model begins from zero",
                     inTester ? " in tester" : "");
         return;
        }
      Load();
     }

   void              Deinit()
     {
      if(m_fileHandle != INVALID_HANDLE)
        {
         FileClose(m_fileHandle);
         m_fileHandle = INVALID_HANDLE;
        }
     }

   bool              IsTrained() const
     {
      if(m_cfg == NULL)
         return false;
      return (m_labelled >= MathMax(10, m_cfg.onlineMinSamples));
     }

   int               Labelled() const { return m_labelled; }
   int               Wins() const { return m_wins; }
   int               Losses() const { return m_losses; }

   //--- May the online model VETO a trade, or may it only RANK? ----
   //  A logistic fit cannot estimate a base rate from one class.
   //  Until it has seen both winners and losers in quantity, its
   //  probability is an artefact of whichever class arrived first, so
   //  it abstains instead of refusing.
   //  v2.62 enforced that with a 200-label floor and lost the model
   //  altogether: Predict() returns -1.0 while untrained, so the blend
   //  into aiProbability and the scored-admission term both went
   //  neutral, and a measured +101.64 became +2.66. v2.63 refits at 30
   //  labels and keeps this guard, which is the narrow claim the data
   //  supports: a fit must have seen both classes in some quantity
   //  before its probability may refuse a trade. The ~27% veto rate it
   //  permits is retained because it was measured to pay, not because
   //  theory endorses a logistic on 35 labels.
   bool              VetoReady() const
     {
      if(m_cfg == NULL)
         return false;
      if(!IsTrained())
         return false;
      int need = MathMax(5, m_cfg.onlineMinSamples / 4);
      return (m_wins >= need && m_losses >= need);
     }
   double            Brier() const { return m_brier; }
   bool              Drift() const { return m_drift; }
   double            DriftScore() const { return m_driftScore; }

   //--- probability from the online model; <0 when untrained -------
   double            Predict(const SXAFeatures &f) const
     {
      if(!IsTrained() || !f.valid || f.count != XAUA_FEATURE_COUNT)
         return -1.0;
      return Sigmoid(Dot(f.v));
     }

   //--- remember the feature snapshot of a new position -----------
   void              RegisterEntry(const ulong ticket, const SXAFeatures &f)
     {
      if(!f.valid || ticket == 0)
         return;
      int n = ArraySize(m_obs);
      if(n >= XAUA_MON_MAX_OBS)
        {
         // drop the oldest labelled observation
         for(int i = 1; i < n; i++)
            m_obs[i - 1] = m_obs[i];
         n = n - 1;
         ArrayResize(m_obs, n);
        }
      ArrayResize(m_obs, n + 1);
      m_obs[n].ticket = ticket;
      for(int i = 0; i < XAUA_FEATURE_COUNT; i++)
         m_obs[n].v[i] = f.v[i];
      m_obs[n].label = 0.0;
      m_obs[n].labelled = false;
     }

   //--- label on close and learn one step -------------------------
   bool              OnClose(const ulong ticket, const double profit)
     {
      if(m_cfg == NULL)
         return false;
      int idx = FindObs(ticket);
      if(idx < 0)
         return false;
      if(m_obs[idx].labelled)
         return false;

      double label = (profit > 0.0) ? 1.0 : 0.0;
      m_obs[idx].label = label;
      m_obs[idx].labelled = true;

      double p = Sigmoid(Dot(m_obs[idx].v));
      m_brierSum += (p - label) * (p - label);
      m_brierN++;
      m_brier = m_brierSum / (double)MathMax(1, m_brierN);

      TrainOne(m_obs[idx].v, label, 0.05);
      if(label > 0.5) m_wins++; else m_losses++;
      m_labelled++;

      PersistRow(m_obs[idx].v, label);
      ComputeDrift();
      return true;
     }

   //--- drift: PSI-lite on the feature stream ---------------------
   void              ComputeDrift()
     {
      int n = ArraySize(m_obs);
      if(n < 40 || m_cfg == NULL)
        {
         m_drift = false;
         m_driftScore = 0.0;
         return;
        }

      int half = n / 2;
      double worst = 0.0;
      double sumShift = 0.0;
      int    counted = 0;

      for(int k = 0; k < XAUA_FEATURE_COUNT; k++)
        {
         double m1 = 0.0, m2 = 0.0, v1 = 0.0, v2 = 0.0;
         for(int i = 0; i < half; i++)
            m1 += (double)m_obs[i].v[k];
         for(int i = half; i < n; i++)
            m2 += (double)m_obs[i].v[k];
         m1 /= (double)half;
         m2 /= (double)(n - half);
         for(int i = 0; i < half; i++)
            v1 += ((double)m_obs[i].v[k] - m1) * ((double)m_obs[i].v[k] - m1);
         for(int i = half; i < n; i++)
            v2 += ((double)m_obs[i].v[k] - m2) * ((double)m_obs[i].v[k] - m2);
         v1 /= (double)MathMax(1, half - 1);
         v2 /= (double)MathMax(1, n - half - 1);
         double sd = MathSqrt(MathMax(1e-9, (v1 + v2) * 0.5));
         double shift = MathAbs(m1 - m2) / sd;
         if(shift > worst)
            worst = shift;
         sumShift += shift;
         counted++;
        }

      m_driftScore = (counted > 0) ? sumShift / (double)counted : 0.0;
      m_drift = (worst > m_cfg.driftThreshold) || (m_driftScore > m_cfg.driftThreshold * 0.6);
     }

   //--- persistence: append-only CSV in MQL5\Files ---------------
   void              PersistRow(const float &v[], const double label)
     {
      if(StringLen(m_file) == 0)
         return;
      if(m_fileHandle == INVALID_HANDLE)
        {
         m_fileHandle = FileOpen(m_file, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_COMMON);
         if(m_fileHandle == INVALID_HANDLE)
            return;
         if(FileSize(m_fileHandle) == 0)
           {
            string header = "time;label";
            for(int i = 0; i < XAUA_FEATURE_COUNT; i++)
               header += StringFormat(";f%d", i);
            FileWrite(m_fileHandle, header);
           }
         FileSeek(m_fileHandle, 0, SEEK_END);
        }
      string line = StringFormat("%s;%.0f", TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS), label);
      for(int i = 0; i < XAUA_FEATURE_COUNT; i++)
         line += StringFormat(";%.6f", (double)v[i]);
      FileWrite(m_fileHandle, line);
      FileFlush(m_fileHandle);
     }

   //--- warm start from previous sessions -------------------------
   void              Load()
     {
      if(StringLen(m_file) == 0)
         return;
      int h = FileOpen(m_file, FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
      if(h == INVALID_HANDLE)
         return;

      int rows = 0;
      while(!FileIsEnding(h) && rows < 5000)
        {
         string line = FileReadString(h);
         if(StringLen(line) < 10)
            continue;
         string parts[];
         int k = StringSplit(line, ';', parts);
         if(k < XAUA_FEATURE_COUNT + 2)
            continue;
         if(StringFind(parts[1], "label") >= 0)
            continue;   // header
         float v[XAUA_FEATURE_COUNT];
         for(int i = 0; i < XAUA_FEATURE_COUNT; i++)
            v[i] = (float)StringToDouble(parts[i + 2]);
         double label = StringToDouble(parts[1]);
         TrainOne(v, label, 0.05);
         rows++;
        }
      FileClose(h);
      if(rows > 0)
        {
         m_labelled = rows;
         PrintFormat("[MONITOR] warm start from %d labelled observations", rows);
        }
     }
  };

#endif // XAUA_MODELMONITOR_MQH
//+------------------------------------------------------------------+
