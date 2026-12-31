"""PC side of the serial link to the board (protocol: top of firmware/main.c)."""
import pathlib, struct, sys
import numpy as np
import serial

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "ml"))
from frames import crc8


def open_board(name=None):
    port = serial.Serial(name or (sys.argv[1] if len(sys.argv) > 1 else "COM16"), 921600, timeout=8)
    port.reset_input_buffer()
    return port


def ask(port, values, duration, damage=False):
    """Sends one segment. Returns frame, ok, score, cycles for features, cycles for model, the 14 features."""
    body = struct.pack("<Hf", len(values), duration) + np.asarray(values, "<f4").tobytes()
    packet = bytearray(b"\xB5" + body + bytes([crc8(body)]))
    if damage:
        packet[12] ^= 0x10
    port.write(packet)
    r = port.read(74)
    assert len(r) == 74, f"short reply ({len(r)} bytes)"
    frame, ok, score, c_feat, c_model = r[:5], r[5], *struct.unpack_from("<fII", r, 6)
    return frame, ok, score, c_feat, c_model, np.frombuffer(r, "<f4", 14, 18)
