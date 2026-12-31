"""The 14 signal features of one telemetry segment (same definitions as the OPSSAT-AD dataset.csv)."""
import numpy as np
from scipy import signal as sig
from scipy.stats import kurtosis, skew

# same order as brain/features.h
FEATURES = ["mean", "var", "std", "kurtosis", "skew", "n_peaks", "smooth10_n_peaks", "smooth20_n_peaks",
            "diff_peaks", "diff2_peaks", "diff_var", "diff2_var", "var_div_duration", "var_div_len"]


def peaks(a):
    return len(sig.find_peaks(a, prominence=0.1 * (np.max(a) - np.min(a)))[0]) if len(a) else 0


def smooth(a, k):
    return np.convolve(a, np.ones(k) / k, mode="same")


def segment_features(values, duration):
    v = np.asarray(values, dtype=np.float64)
    d1, d2 = np.diff(v), np.diff(v, n=2)
    with np.errstate(all="ignore"):
        var = np.var(v)
        f = [np.mean(v), var, np.std(v), kurtosis(v), skew(v), peaks(v), peaks(smooth(v, 10)), peaks(smooth(v, 20)),
             peaks(d1), peaks(d2), np.var(d1), np.var(d2), var / duration if duration else 0.0, var / len(v)]
    return np.nan_to_num(np.array(f, dtype=np.float64), nan=0.0, posinf=0.0, neginf=0.0)
