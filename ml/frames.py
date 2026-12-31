"""The 5-byte frames: start byte, 3 data bytes, CRC-8. Python twin of brain/frame.c."""
import numpy as np


def crc8(data):
    crc = 0
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07) & 0xFF if crc & 0x80 else (crc << 1) & 0xFF
    return crc


def assess_frame(score, thr):
    """Frame for one model score. The score is rescaled so that the threshold becomes 0.5 (float32, like the C code)."""
    f = np.float32
    p, thr = f(score), f(thr)
    p = f(0.5) * p / thr if p < thr else f(0.5) + f(0.5) * (p - thr) / (f(1) - thr)
    p = min(max(p, f(0)), f(1))
    risk = int(f(p * f(255) + f(0.5)))
    sev = 8 + min(3, int(f((p - f(0.5)) * f(8)))) if p >= f(0.5) else 0
    return bytes([0xA5, 1, sev, risk, crc8([1, sev, risk])])
