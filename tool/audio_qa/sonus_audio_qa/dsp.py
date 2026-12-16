"""Signal helpers: levels, BS.1770 loudness, true peak, onsets, alignment."""

from __future__ import annotations

import math

import numpy as np
from scipy import signal

EPS = 1e-12


def db(x: float | np.ndarray) -> float | np.ndarray:
    return 20 * np.log10(np.maximum(np.abs(x), EPS))


def mono(x: np.ndarray) -> np.ndarray:
    return x.mean(axis=1) if x.ndim == 2 else x


def window_rms_db(x: np.ndarray, win: int) -> np.ndarray:
    """RMS level (dBFS, power over channels) of consecutive [win]-frame windows."""
    n = (x.shape[0] // win) * win
    if n == 0:
        return np.zeros(0)
    p = (x[:n].astype(np.float64) ** 2).reshape(-1, win, x.shape[1] if x.ndim == 2 else 1).mean(axis=(1, 2))
    return 10 * np.log10(p + EPS)


def moving_sum(x: np.ndarray, width: int) -> np.ndarray:
    """Centred moving sum of a 1-D array (same length)."""
    c = np.concatenate(([0.0], np.cumsum(x, dtype=np.float64)))
    half = width // 2
    idx = np.arange(len(x))
    lo = np.clip(idx - half, 0, len(x))
    hi = np.clip(idx - half + width, 0, len(x))
    return c[hi] - c[lo]


def runs(mask: np.ndarray) -> list[tuple[int, int]]:
    """[start, end) runs where [mask] is true."""
    if mask.size == 0:
        return []
    m = np.concatenate(([False], mask.astype(bool), [False]))
    d = np.diff(m.astype(np.int8))
    starts = np.flatnonzero(d == 1)
    ends = np.flatnonzero(d == -1)
    return list(zip(starts.tolist(), ends.tolist()))


# ---- BS.1770 loudness ------------------------------------------------------------


def k_weighting(fs: int) -> tuple[np.ndarray, np.ndarray]:
    """BS.1770-4 K-weighting (pre-filter shelf + RLB high-pass) as one SOS cascade, any rate."""
    # Stage 1: high shelf (coefficients derived for arbitrary fs, as in libebur128).
    f0, g, q = 1681.974450955533, 3.999843853973347, 0.7071752369554196
    k = math.tan(math.pi * f0 / fs)
    vh = 10 ** (g / 20)
    vb = vh**0.4996667741545416
    a0 = 1 + k / q + k * k
    b1 = [(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0]
    a1 = [1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
    # Stage 2: RLB high-pass.
    f0, q = 38.13547087602444, 0.5003270373238773
    k = math.tan(math.pi * f0 / fs)
    a0 = 1 + k / q + k * k
    b2 = [1.0, -2.0, 1.0]
    a2 = [1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
    sos = np.array([b1 + a1, b2 + a2])
    return sos, sos


def k_power(x: np.ndarray, fs: int) -> np.ndarray:
    """Per-frame K-weighted power summed over channels (L+R, unit weights)."""
    sos, _ = k_weighting(fs)
    y = signal.sosfilt(sos, x.astype(np.float64), axis=0)
    return (y**2).sum(axis=1) if y.ndim == 2 else y**2


def loudness_series(x: np.ndarray, fs: int, window_s: float = 3.0, hop_s: float = 0.1) -> tuple[np.ndarray, np.ndarray]:
    """Short-term (3 s) or momentary (0.4 s) loudness in LUFS, with window-centre times in seconds."""
    p = k_power(x, fs)
    w = int(window_s * fs)
    h = int(hop_s * fs)
    if len(p) < w:
        return np.zeros(0), np.zeros(0)
    c = np.concatenate(([0.0], np.cumsum(p)))
    starts = np.arange(0, len(p) - w + 1, h)
    mean = (c[starts + w] - c[starts]) / w
    return -0.691 + 10 * np.log10(mean + EPS), (starts + w / 2) / fs


def integrated_loudness(x: np.ndarray, fs: int) -> float:
    """BS.1770 gated integrated loudness (absolute -70 LUFS, relative -10 LU gates)."""
    lm, _ = loudness_series(x, fs, 0.4, 0.1)
    if lm.size == 0:
        return float("nan")
    lm = lm[lm > -70]
    if lm.size == 0:
        return float("nan")
    rel = 10 * np.log10(np.mean(10 ** ((lm + 0.691) / 10))) - 0.691 - 10
    gated = lm[lm > rel]
    return float(10 * np.log10(np.mean(10 ** ((gated + 0.691) / 10))) - 0.691)


# ---- True peak -----------------------------------------------------------------


def true_peak_db(x: np.ndarray, oversample: int = 4, chunk: int = 1 << 18) -> float:
    """Maximum inter-sample peak (dBTP) by polyphase oversampling, in chunks to bound memory."""
    peak = 0.0
    pad = 64
    for c in range(x.shape[1] if x.ndim == 2 else 1):
        ch = x[:, c] if x.ndim == 2 else x
        for s in range(0, len(ch), chunk):
            lo = max(0, s - pad)
            hi = min(len(ch), s + chunk + pad)
            y = signal.resample_poly(ch[lo:hi].astype(np.float64), oversample, 1)
            core = y[(s - lo) * oversample : (s - lo + min(chunk, len(ch) - s)) * oversample]
            if core.size:
                peak = max(peak, float(np.max(np.abs(core))))
    return float(db(peak))


# ---- Onsets and alignment ------------------------------------------------------------


def onset_envelope(x: np.ndarray, fs: int, hop: int = 256, n_fft: int = 1024) -> np.ndarray:
    """Half-wave rectified log-spectral flux, one value per hop."""
    m = mono(x).astype(np.float64)
    if len(m) < n_fft:
        return np.zeros(0)
    _, _, z = signal.stft(m, fs, nperseg=n_fft, noverlap=n_fft - hop, boundary=None, padded=False)
    mag = np.log1p(100 * np.abs(z))
    flux = np.maximum(np.diff(mag, axis=1), 0).sum(axis=0)
    flux = np.concatenate(([0.0], flux))
    flux -= flux.mean()
    return flux


def xcorr_lag(a: np.ndarray, b: np.ndarray, max_lag: int) -> tuple[int, float]:
    """Lag L (|L| <= max_lag) maximising sum a[n] * b[n + L], and the normalised peak."""
    a = a - a.mean()
    b = b - b.mean()
    n = len(a) + len(b)
    nfft = 1 << (n - 1).bit_length()
    r = np.fft.irfft(np.conj(np.fft.rfft(a, nfft)) * np.fft.rfft(b, nfft), nfft)
    lags = np.concatenate((np.arange(0, max_lag + 1), np.arange(-max_lag, 0)))
    vals = np.concatenate((r[: max_lag + 1], r[nfft - max_lag :]))
    i = int(np.argmax(vals))
    norm = math.sqrt(float(np.dot(a, a)) * float(np.dot(b, b))) + EPS
    return int(lags[i]), float(vals[i] / norm)


def find_excerpt(haystack: np.ndarray, needle: np.ndarray) -> tuple[int, float]:
    """Offset of [needle] in [haystack] (mono) by normalised cross-correlation, and its score."""
    h = haystack.astype(np.float64)
    nd = needle.astype(np.float64) - needle.mean()
    n = len(nd)
    if n == 0 or len(h) < n:
        return 0, 0.0
    corr = signal.fftconvolve(h, nd[::-1], mode="valid")
    c = np.concatenate(([0.0], np.cumsum(h)))
    c2 = np.concatenate(([0.0], np.cumsum(h * h)))
    sums = c[n:] - c[:-n]
    energy = (c2[n:] - c2[:-n]) - sums * sums / n
    score = corr / (np.sqrt(np.maximum(energy, EPS)) * math.sqrt(float(np.dot(nd, nd))) + EPS)
    i = int(np.argmax(score))
    return i, float(score[i])
