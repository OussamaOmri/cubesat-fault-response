"""Runs the C feature extractor and model on all segments and compares them with Python.
Build first: make -C brain (on Windows this script calls the program through WSL)."""
import json, os, struct, subprocess, sys
from pathlib import Path
import joblib
import numpy as np
from data import load_segments
from features import FEATURES, segment_features

ROOT = Path(__file__).resolve().parent.parent
OUT = Path(__file__).resolve().parent / "out"


def load_all():
    """(segment id, values, duration in seconds) for every segment."""
    for sid, g in load_segments().groupby("segment", sort=False):
        yield sid, g.value.values, int((g.timestamp.iloc[-1] - g.timestamp.iloc[0]).total_seconds()) % 86400


def main():
    segs = list(load_all())
    blob = struct.pack("<i", len(segs)) + b"".join(
        struct.pack("<id", len(v), d) + v.astype("<f8").tobytes() for _, v, d in segs)
    (OUT / "segments.bin").write_bytes(blob)
    args = ["brain/test_features", "ml/out/segments.bin", "ml/out/features_c.bin", "ml/out/proba_c.bin"]
    wsl = ["wsl", "-d", "Ubuntu-24.04", "--"] if os.name == "nt" else []
    subprocess.run(wsl + ["./" + args[0]] + args[1:], check=True, cwd=ROOT)
    py = np.array([segment_features(v, d) for _, v, d in segs])
    p_c = np.fromfile(OUT / "proba_c.bin", "<f4")
    p_py = joblib.load(OUT / "model.joblib").predict_proba(py)[:, 1]
    thr = json.load(open(OUT / "threshold.json"))["threshold"]
    flips = int(((p_c >= thr) != (p_py >= thr)).sum())
    same = int((np.abs(p_c - p_py) < 1e-4).sum())
    # C counts in 32-bit floats and Python in 64-bit: in a few segments one signal peak more or less is counted
    ok = same >= 0.99 * len(segs)
    print(f"{len(segs)} segments: same score in {same}, different alarm decision in {flips}")
    print("C vs PYTHON", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
