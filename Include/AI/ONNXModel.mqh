//+------------------------------------------------------------------+
//|                                                   ONNXModel.mqh  |
//|  L4 - ONNX meta-label filter. FAIL-CLOSED: any missing file,     |
//|  shape mismatch, run failure or non-finite probability means     |
//|  NO TRADE. The model can never bypass a risk rule.               |
//+------------------------------------------------------------------+
#ifndef XAUA_ONNXML_MQH
#define XAUA_ONNXML_MQH

#include "../Core/Defs.mqh"
#include "../Core/Utils.mqh"
#include "../Core/Config.mqh"
#include "FeatureEngine.mqh"

class CXAONNXModel
  {
private:
   CXAConfig   *m_cfg;
   long         m_handle;
   string       m_file;
   bool         m_common;
   int          m_features;
   double       m_threshold;
   double       m_thresholdMicro;
   string       m_signature;
   long         m_fileSize;
   datetime     m_fileTime;
   bool         m_ready;

public:
                     CXAONNXModel()
     {
      m_cfg = NULL;
      m_handle = INVALID_HANDLE;
      m_file = "";
      m_common = false;
      m_features = XAUA_FEATURE_COUNT;
      m_threshold = 0.55;
      m_thresholdMicro = 0.65;
      m_signature = "";
      m_fileSize = 0;
      m_fileTime = 0;
      m_ready = false;
     }

   bool              IsReady() const { return m_ready; }
   string            Signature() const { return m_signature; }

   //--- initialise; returns false with a readable reason ----------
   bool              Init(CXAConfig *cfg, string &reason)
     {
      reason = "";
      m_cfg = cfg;
      m_ready = false;
      m_file = cfg.aiModelFile;
      m_common = cfg.aiModelInCommon;
      m_threshold = cfg.aiMinProbability;
      m_thresholdMicro = cfg.aiMicroMinProbability;

      if(StringLen(m_file) == 0)
        {
         reason = "model filename empty";
         return false;
        }

      int flags = FILE_READ | FILE_BIN | FILE_SHARE_READ;
      if(m_common)
         flags |= FILE_COMMON;
      int fh = FileOpen(m_file, flags);
      if(fh == INVALID_HANDLE)
        {
         reason = StringFormat("model '%s' not found (%s)", m_file,
                               m_common ? "Common\\Files" : "MQL5\\Files");
         return false;
        }
      m_fileSize = (long)FileSize(fh);
      FileClose(fh);
      if(m_fileSize <= 0)
        {
         reason = "model file empty";
         return false;
        }

      m_handle = OnnxCreate(m_file, (uint)(m_common ? ONNX_COMMON_FOLDER : ONNX_DEFAULT));
      if(m_handle == INVALID_HANDLE)
        {
         reason = "OnnxCreate failed (operator/opset not supported?)";
         return false;
        }

      long shape[2];
      shape[0] = 1;
      shape[1] = (long)m_features;
      if(!OnnxSetInputShape(m_handle, 0, shape))
        {
         reason = "OnnxSetInputShape failed";
         Deinit();
         return false;
        }

      long outShape[2];
      outShape[0] = 1;
      outShape[1] = 1;
      if(!OnnxSetOutputShape(m_handle, 0, outShape))
        {
         reason = "OnnxSetOutputShape failed (model must emit a plain probability tensor)";
         Deinit();
         return false;
        }

      m_signature = StringFormat("%s|%I64d bytes|%s", m_file, m_fileSize, TimeToString(TimeCurrent()));
      m_ready = true;
      PrintFormat("[AI] model loaded: %s", m_signature);
      return true;
     }

   void              Deinit()
     {
      if(m_handle != INVALID_HANDLE)
        {
         OnnxRelease(m_handle);
         m_handle = INVALID_HANDLE;
        }
      m_ready = false;
     }

   //--- inference: bar-close only, shape-checked -----------------
   bool              Predict(const SXAFeatures &features, double &probability, string &reason)
     {
      probability = 0.0;
      reason = "";
      if(!m_ready || m_handle == INVALID_HANDLE)
        {
         reason = "model not ready";
         return false;
        }
      if(!features.valid || features.count != m_features)
        {
         reason = StringFormat("feature shape mismatch (%d vs %d)", features.count, m_features);
         return false;
        }

      matrixf featuresMx(1, m_features);
      for(int i = 0; i < m_features; i++)
         featuresMx[0][i] = features.v[i];

      matrixf probabilityMx(1, 1);
      if(!OnnxRun(m_handle, ONNX_DEFAULT, featuresMx, probabilityMx))
        {
         reason = "OnnxRun failed";
         return false;
        }

      double p = (double)probabilityMx[0][0];
      if(!MathIsValidNumber(p) || p < 0.0 || p > 1.0)
        {
         reason = StringFormat("invalid probability %.6f", p);
         return false;
        }
      probability = p;
      return true;
     }

   bool              PassesThreshold(const double probability, const bool microTier) const
     {
      double threshold = microTier ? m_thresholdMicro : m_threshold;
      return (probability >= threshold);
     }

   double            Threshold(const bool microTier) const
     {
      return microTier ? m_thresholdMicro : m_threshold;
     }
  };

#endif // XAUA_ONNXML_MQH
//+------------------------------------------------------------------+
