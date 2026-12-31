"""python ml/replay.py         writes the inputs for tb_replay (test segments: telemetry and brain frames) and the expected levels
python ml/replay.py check   compares the VHDL result with the expected levels and prints what guard and model catch"""
import json, sys
from pathlib import Path
import numpy as np
import pandas as pd
from data import load_dataset, split

ROOT = Path(__file__).resolve().parent.parent
SIM = ROOT / "sim"
OUT = Path(__file__).resolve().parent / "out"


def level(sev):
    return 0 if sev == 0 else 1 if sev <= 3 else 2 if sev <= 7 else 3 if sev <= 11 else 4


def prepare():
    from frames import assess_frame
    from guard import segments, limits, guard
    segs = segments()
    lim = limits(segs)
    proba = dict(zip(segs, np.fromfile(OUT / "proba_c.bin", "<f4")))
    thr = json.load(open(OUT / "threshold.json"))["threshold"]
    frames, lines, rows = [], [], []
    for sid in split(load_dataset())[1].segment:
        c, anomaly, _, v = segs[sid]
        frame = assess_frame(proba[sid], thr)
        g, m = level(max(guard(v, lim[c]))), level(frame[2])
        frames.append(frame.hex().upper())
        lines += [f"{c} {len(v)}"] + [str(x) for x in v]
        rows.append(dict(anomaly=anomaly, lvl_guard=g, lvl_model=m, lvl_all=max(g, m)))
    (SIM / "replay_frames.hex").write_text("\n".join(frames) + "\n", newline="\n")
    (SIM / "telem_replay.txt").write_text("\n".join(lines) + "\n", newline="\n")
    pd.DataFrame(rows).to_csv(SIM / "replay_expect.csv", index=False)


def check():
    e, r = pd.read_csv(SIM / "replay_expect.csv"), pd.read_csv(SIM / "replay_result.csv")
    if len(e) != len(r):
        print(f"REPLAY FAIL: {len(r)} result rows, {len(e)} expected")
        return 1
    wrong = int(((e.lvl_guard != r.lvl_guard) | (e.lvl_all != r.lvl_all)).sum())
    a, g, m = e.anomaly == 1, r.lvl_guard > 0, e.lvl_model > 0
    for name, hit in (("model", m), ("guard", g), ("either one", g | m), ("both", g & m)):
        print(f"{name:11s} caught {int((hit & a).sum())} of {int(a.sum())}, false alarms {int((hit & ~a).sum())} of {int((~a).sum())}")
    print(f"REPLAY {'FAIL' if wrong else 'PASS'}: {len(e)} segments, VHDL differs from Python in {wrong}")
    return 1 if wrong else 0


if __name__ == "__main__":
    if sys.argv[1:] == ["check"]:
        sys.exit(check())
    prepare()
