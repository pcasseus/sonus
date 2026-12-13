"""Independent reference values for F0-2-D (PC decode with libsndfile).

Loudness: pyloudnorm 0.1.1 Meter(filter_class='DeMan') (exact BS.1770 filter
constants), integrated (BS.1770-4 gating). LRA: EBU Tech 3342, own numpy
implementation (3 s windows, 100 ms step, -70 / -20 LU gates, 10th-95th
percentile). True peak: max |x| after 16x polyphase oversampling
(scipy resample_poly). Energy: mean(L,R) resampled to 11025 Hz, RMS per
100 ms. Lossy files are decoded by libsndfile (mpg123 / libopus), not the
phone's decoder, so small differences are expected for them.
"""
import json, sys
import numpy as np, soundfile as sf, pyloudnorm as pyln
from scipy.signal import resample_poly, sosfilt

def lra(x, rate, meter):
    # Short-term (3 s) power per 100 ms step using the meter's K filter.
    y = x.copy()
    for f in meter._filters.values():
        y = f.apply_filter(y)
    w = np.array([1.0, 1.0, 1.0, 1.41, 1.41][: y.shape[1]])
    seg = rate // 10
    n = y.shape[0] // seg
    p = np.array([(np.mean(y[i*seg:(i+1)*seg] ** 2, axis=0) * w).sum() for i in range(n)])
    st = np.array([p[i:i+30].mean() for i in range(max(0, n - 29))])
    L = -0.691 + 10 * np.log10(np.maximum(st, 1e-30))
    L = L[L > -70]
    if len(L) == 0: return None
    gate = -0.691 + 10 * np.log10(np.mean(10 ** ((L + 0.691) / 10))) - 20
    L = np.sort(L[L > gate])
    at = lambda q: L[int(round((len(L) - 1) * q))]
    return float(at(0.95) - at(0.10))

out = {}
for path in sys.argv[1:]:
    name = path.replace('\\', '/').split('/')[-1]
    x, rate = sf.read(path, dtype='float64', always_2d=True)
    ref = {"rate": rate, "channels": x.shape[1], "frames": int(x.shape[0])}
    ref["samplePeak"] = float(np.max(np.abs(x)))
    tp = max(float(np.max(np.abs(resample_poly(x[:, c], 16, 1)))) for c in range(x.shape[1]))
    ref["truePeak16x"] = tp
    if x.shape[1] <= 2:
        meter = pyln.Meter(rate, filter_class='DeMan')
        L = meter.integrated_loudness(x)
        ref["integratedLufs"] = None if not np.isfinite(L) else float(L)
        ref["lraLu"] = lra(x, rate, meter)
    mono = x.mean(axis=1)
    from math import gcd
    g = gcd(rate, 11025)
    m11 = resample_poly(mono, 11025 // g, rate // g)
    seg = 11025 // 10 if False else None
    pts = []
    for k in range(int(np.ceil(len(m11) * 10 / 11025))):
        a, b = k * 11025 // 10, min((k + 1) * 11025 // 10, len(m11))
        ms = np.mean(m11[a:b] ** 2) if b > a else 0
        pts.append(-120.0 if ms <= 0 else max(-120.0, 10 * np.log10(ms)))
    ref["energyDbfs11025"] = [round(v, 3) for v in pts]
    out[name] = ref
    print(name, {k: (round(v, 4) if isinstance(v, float) else v) for k, v in ref.items() if k != "energyDbfs11025"})
json.dump(out, open(sys.argv[0].replace('compute_references.py', 'references/references.json'), 'w'))
