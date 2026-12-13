"""Per-source performance summary of F0-2-D plan results."""
import json, sys, statistics as st, collections
def med(v): v = [x for x in v if x is not None]; return st.median(v) if v else None
def fmt(x, f='{:.1f}'): return '-' if x is None else f.format(x)
for path in sys.argv[1:]:
    full = collections.defaultdict(list); canc = collections.defaultdict(list)
    for l in open(path):
        r = json.loads(l)
        if r['kind'] in ('full', 'analysis'): full[r['id']].append(r)
        else: canc[r['id']].append(r)
    print('==', path.split('/')[-1])
    print(f"{'id':20} {'rtfMed':>6} {'rtfMin':>6} {'wallMs':>7} {'compMs':>6} {'memDMB':>6} {'cancelNat':>9} {'cancelRT':>8} status")
    for i, v in full.items():
        rtf = [r['realtimeFactor'] for r in v]
        mem = max((r['peakMemoryBytes'] - r['startMemoryBytes']) / 1e6 for r in v)
        stat = {(r.get('analysis') or {}).get('status') or r.get('outcome') for r in v}
        c = canc.get(i, [])
        cn = max((r['nativeCancelLatencyMs'] for r in c if r.get('nativeCancelLatencyMs') is not None), default=None)
        cr = max((r['cancelRoundTripMs'] for r in c if r.get('cancelRoundTripMs') is not None), default=None)
        cs = {(r.get('analysis') or {}).get('status') or r.get('outcome') for r in c}
        print(f"{i:20} {med(rtf):6.1f} {min(rtf):6.1f} {med([r['wallTimeMs'] for r in v]):7.0f} {fmt(med([r.get('computeTimeMs') for r in v])):>6} {mem:6.1f} {fmt(cn,'{:.2f}'):>9} {fmt(cr,'{:.1f}'):>8} {stat} {cs or ''}")
