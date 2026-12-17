"""A model of the master bus's true-peak limiter (android .../mix/TruePeakLimiter.kt).

The capture's output channels are taken after the limiter, the deck channels
before it. When two loud songs overlap, the limiter lowers the whole mix for a
moment; without this model that reads as a fade-gain error on both decks.

`gain_curve` returns, for every frame of a planned pre-limiter mix, the gain
the limiter would apply to that frame (1.0 below the ceiling). It mirrors the
Kotlin algorithm: 4x-oversampled peak estimate, the required gain held as a
sliding minimum over the lookahead window, averaged over the same window,
then exponential release.
"""

from __future__ import annotations

import numpy as np
from scipy.ndimage import minimum_filter1d

CEILING_DBTP = -1.0
LOOKAHEAD_MS = 1.5
RELEASE_MS = 80.0
INTERP_HALF = 16
INTERP_TAPS = INTERP_HALF * 2


def _interp_table() -> np.ndarray:
    beta = 7.0
    i0b = np.i0(beta)
    rows = []
    for p in (1, 2, 3):
        frac = p / 4.0
        x = (np.arange(INTERP_TAPS) - INTERP_HALF + 1) - frac
        w = np.abs(x) / INTERP_HALF
        win = np.where(w >= 1, 0.0, np.i0(beta * np.sqrt(np.clip(1 - w * w, 0, None))) / i0b)
        rows.append(np.sinc(x) * win)
    return np.array(rows, dtype=np.float32)


_INTERP = _interp_table()


def _peaks(mix: np.ndarray) -> np.ndarray:
    """Per frame c: max |sample| at c and the three 4x points after it, both channels."""
    n = mix.shape[0]
    peak = np.abs(mix).max(axis=1).astype(np.float64)
    pad = np.zeros((n + INTERP_TAPS, mix.shape[1]), dtype=np.float64)
    # Tap k of point c reads frame c - INTERP_HALF + 1 + k.
    pad[INTERP_HALF - 1 : INTERP_HALF - 1 + n] = mix
    for row in _INTERP:
        for ch in range(mix.shape[1]):
            v = np.correlate(pad[:, ch], row.astype(np.float64), mode="valid")[:n]
            peak = np.maximum(peak, np.abs(v))
    return peak


def gain_curve(mix: np.ndarray, fs: int, ceiling_dbtp: float = CEILING_DBTP,
               lookahead_ms: float = LOOKAHEAD_MS, release_ms: float = RELEASE_MS) -> np.ndarray:
    """Gain the limiter applies to each frame of `mix` (frames x 2), aligned to `mix` (not delayed)."""
    mix = np.asarray(mix, dtype=np.float64)
    n = mix.shape[0]
    if n == 0:
        return np.ones(0)
    ceiling = 10 ** (ceiling_dbtp / 20)
    lookahead = max(1, int(lookahead_ms * fs / 1000))
    window = lookahead + 1
    coef = 1 - np.exp(-1.0 / (release_ms * fs / 1000))
    need_c = np.minimum(1.0, ceiling / np.maximum(_peaks(mix), 1e-12))
    # The Kotlin limiter evaluates frame c = n - INTERP_HALF when frame n arrives.
    need = np.ones(n)
    need[INTERP_HALF:] = need_c[: n - INTERP_HALF]
    if need.min() >= 1.0:
        return np.ones(n)
    # Sliding minimum over the last `window` values (inclusive of n).
    centred = minimum_filter1d(need, size=window, mode="nearest")
    shift = (window - 1) - window // 2
    held = np.minimum.accumulate(need)
    held[shift:] = centred[: n - shift] if shift else centred
    # Running mean of the held values over `window`.
    c = np.concatenate([[0.0], np.cumsum(1 - held)])
    lo = np.maximum(np.arange(n) + 1 - window, 0)
    smoothed = 1 - (c[np.arange(n) + 1] - c[lo]) / window
    gain = np.empty(n)
    g = 1.0
    for i in range(n):
        s = smoothed[i]
        if s >= 1.0 and g >= 1.0:
            gain[i] = 1.0
            continue
        g = min(s, g + (1 - g) * coef)
        gain[i] = g
    # Frame n's gain is applied to input frame n - latency.
    latency = INTERP_HALF + lookahead
    if n <= latency:
        return np.full(n, gain[-1])
    # The last `latency` frames would be released by audio after the span: hold the last gain.
    out = np.full(n, gain[-1])
    out[: n - latency] = gain[latency:]
    return out
