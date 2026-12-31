"""Sends the 529 test segments to the board and compares every answer with the PC build of the same C code.
Run ml/check_c.py and ml/replay.py first. Usage: python firmware/board_test.py [COM16]"""
import pathlib, struct, sys
import numpy as np
import serial

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "ml"))
from check_c import load_all
from data import load_dataset, split
from frames import crc8

OUT = ROOT / "ml" / "out"
feat_c = np.fromfile(OUT / "features_c.bin", "<f4").reshape(-1, 14)
proba_c = np.fromfile(OUT / "proba_c.bin", "<f4")
segs = {sid: (i, v, d) for i, (sid, v, d) in enumerate(load_all())}
want_frames = (ROOT / "sim" / "replay_frames.hex").read_text().split()
port = serial.Serial(sys.argv[1] if len(sys.argv) > 1 else "COM16", 921600, timeout=8)
port.reset_input_buffer()


def ask(values, duration, damage=False):
    body = struct.pack("<Hf", len(values), duration) + np.asarray(values, "<f4").tobytes()
    packet = bytearray(b"\xB5" + body + bytes([crc8(body)]))
    if damage:
        packet[12] ^= 0x10
    port.write(packet)
    r = port.read(74)
    assert len(r) == 74, f"short reply ({len(r)} bytes)"
    frame, ok, score, c_feat, c_model = r[:5], r[5], *struct.unpack_from("<fII", r, 6)
    return frame, ok, score, c_feat, c_model, np.frombuffer(r, "<f4", 14, 18)


frame, ok, *_ = ask(np.sin(np.arange(60) / 5) * 1e-5, 60, damage=True)
damaged_rejected = ok == 0 and frame == b"\xFF" * 5
bad, ms_feat, ms_model = 0, [], []
for sid, want in zip(split(load_dataset())[1].segment, want_frames):
    i, v, d = segs[sid]
    frame, ok, score, c_feat, c_model, feats = ask(v, d)
    bad += not (ok == 1 and frame.hex().upper() == want and np.array_equal(feats, feat_c[i]) and abs(score - proba_c[i]) < 1e-6)
    ms_feat.append(c_feat / 72e3)
    ms_model.append(c_model / 72e3)
print(f"{len(want_frames)} segments, {bad} differ from the PC build; damaged request rejected: {damaged_rejected}")
print(f"features: mean {np.mean(ms_feat):.1f} ms, worst {np.max(ms_feat):.0f} ms; model: {np.mean(ms_model):.2f} ms")
sys.exit(0 if bad == 0 and damaged_rejected else 1)
