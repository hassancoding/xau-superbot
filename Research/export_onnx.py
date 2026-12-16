"""Export the trained meta-model to ONNX with the contract the EA expects.

The EA (`Include/AI/ONNXModel.mqh`) sets
    OnnxSetInputShape(handle, 0, [1,24])
    OnnxSetOutputShape(handle, 0, [1,1])
so the exported graph must have exactly ONE input `float32[1,24]` and exactly
ONE output `float32[1,1]` carrying P(target before stop).

A scikit-learn classifier exports `label` plus a `[1,2]` probabilities tensor,
which does not fit that contract. This script therefore performs a small graph
surgery: it gathers column 1 of the probabilities tensor (the positive class)
and exposes it as the single output.

Usage
-----
    python export_onnx.py --dataset dataset.csv --kind gbt --out xau_meta.onnx

Place the resulting file in `MQL5\\Files\\xau_meta.onnx` (or `Common\\Files` and
set InpAiModelInCommon=true), then set InpAiEnabled=true only after
train_meta.py shows a positive lower bound at your chosen threshold.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

from xaua_common import FEATURE_NAMES, N_FEATURES, default_files_dir, load_dataset

MIN_ROWS = 200


def require(mod: str, hint: str):
    try:
        return __import__(mod)
    except Exception:  # pragma: no cover - environment dependent
        print(f"[export_onnx] missing dependency '{mod}'. {hint}", file=sys.stderr)
        raise SystemExit(3)


def build_estimator(kind: str):
    from sklearn.ensemble import GradientBoostingClassifier
    from sklearn.linear_model import LogisticRegression
    from sklearn.pipeline import Pipeline
    from sklearn.preprocessing import StandardScaler

    if kind == "logistic":
        return Pipeline([
            ("scale", StandardScaler()),
            ("clf", LogisticRegression(C=0.5, max_iter=1000, class_weight="balanced")),
        ])
    return GradientBoostingClassifier(
        n_estimators=150, learning_rate=0.05, max_depth=2,
        subsample=0.8, random_state=7,
    )


def to_single_probability(onnx_model):
    """Reduce a classifier graph to one [1,1] probability output."""
    import onnx
    from onnx import TensorProto, helper, numpy_helper

    prob_name = None
    for out in onnx_model.graph.output:
        if "probab" in out.name.lower() or "probab" in (out.doc_string or "").lower():
            prob_name = out.name
            break
    if prob_name is None:
        # fall back: the output whose last dimension is 2
        for out in onnx_model.graph.output:
            dims = out.type.tensor_type.shape.dim
            if len(dims) == 2 and dims[1].dim_value == 2:
                prob_name = out.name
                break
    if prob_name is None:
        raise RuntimeError("could not locate the [N,2] probability output in the exported graph")

    idx = numpy_helper.from_array(np.array([1], dtype=np.int64), name="xaua_pos_class")
    onnx_model.graph.initializer.append(idx)
    gather = helper.make_node(
        "Gather",
        inputs=[prob_name, "xaua_pos_class"],
        outputs=["probability"],
        axis=1,
        name="xaua_gather_positive_class",
    )
    onnx_model.graph.node.append(gather)

    new_out = helper.make_tensor_value_info("probability", TensorProto.FLOAT, [1, 1])
    del onnx_model.graph.output[:]
    onnx_model.graph.output.append(new_out)
    return onnx_model


def main() -> int:
    ap = argparse.ArgumentParser(description="Export the XAUA meta-model to ONNX")
    ap.add_argument("--dataset", default="dataset.csv")
    ap.add_argument("--kind", choices=["logistic", "gbt"], default="gbt")
    ap.add_argument("--out", default=None, help="output .onnx path")
    ap.add_argument("--verify", action="store_true",
                    help="run onnxruntime (if installed) against a random row")
    args = ap.parse_args()

    require("sklearn", "pip install scikit-learn")
    require("skl2onnx", "pip install skl2onnx onnx")
    import onnx
    from skl2onnx import to_onnx
    from skl2onnx.common.data_types import FloatTensorType

    df = load_dataset(args.dataset)

    if "label" not in df.columns:
        raise SystemExit("dataset has no label column")
    if len(df) < MIN_ROWS:
        print(f"[export_onnx] REFUSED: {len(df)} rows (< {MIN_ROWS}). "
              f"Exporting a model this thin would put an overfitted veto in the loop.",
              file=sys.stderr)
        return 2

    X = df[[f"x{i}" for i in range(N_FEATURES)]].to_numpy(dtype=np.float32)
    y = df["label"].to_numpy(dtype=int)
    if len(np.unique(y)) < 2:
        raise SystemExit("dataset contains a single class; nothing to fit")

    est = build_estimator(args.kind)
    est.fit(X, y)

    onnx_model = to_onnx(
        est,
        initial_types=[("features", FloatTensorType([1, N_FEATURES]))],
        options={"zipmap": False},
        target_opset=15,
    )
    onnx_model = to_single_probability(onnx_model)
    onnx.checker.check_model(onnx_model)

    out = Path(args.out) if args.out else default_files_dir() / "xau_meta.onnx"
    out.parent.mkdir(parents=True, exist_ok=True)
    onnx.save(onnx_model, str(out))

    print(f"[export_onnx] wrote {out}")
    print(f"[export_onnx] input  'features' float32[1,{N_FEATURES}]"
          f"  ->  output 'probability' float32[1,1]")
    print("[export_onnx] feature order (must match FeatureEngine.mqh):")
    for i, name in enumerate(FEATURE_NAMES):
        print(f"    {i:2d}  {name}")

    if args.verify:
        try:
            import onnxruntime as ort
        except Exception:
            print("[export_onnx] onnxruntime not installed, skipping --verify")
            return 0
        sess = ort.InferenceSession(str(out), providers=["CPUExecutionProvider"])
        probe = X[:1]
        got = sess.run(None, {sess.get_inputs()[0].name: probe})[0]
        ref = est.predict_proba(probe)[:, 1].reshape(1, 1)
        print(f"[export_onnx] verify: onnx={got.ravel()[0]:.6f} sklearn={ref.ravel()[0]:.6f}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
