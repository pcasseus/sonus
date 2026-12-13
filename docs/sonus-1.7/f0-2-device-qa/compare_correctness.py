"""Compare device analysis records against independent PC references."""
import json, sys, math
D = 'C:/Projects/Sonus/test_runs/2026-12-13-f02d-device-qa'
ref = json.load(open(f'{D}/references/references.json'))
def db(x): return 20 * math.log10(x) if x and x > 0 else None
def f(x, n=2): return '-' if x is None else f'{x:.{n}f}'
ids = {'G1-flac-44k16': 'G1_flac_44k_16bit.flac', 'G2-flac-48k24': 'G2_flac_48k_24bit.flac', 'G3-opus-48k': 'G3_opus_48k.opus',
       'G4-mp3-vbr-48k': 'G4_mp3_vbr_48k.mp3', 'G5-mp3-cbr-48k': 'G5_mp3_cbr_48k.mp3', 'G6-mp3-vbr-44k': 'G6_mp3_vbr_44k.mp3'}
for path in sys.argv[1:]:
    print('==', path.split('/')[-1])
    print(f"{'id':34} {'status':10} {'I dev':>7} {'I ref':>7} {'dI':>6} {'LRA d':>6} {'LRA r':>6} {'SP dev':>7} {'SP ref':>7} {'TP dev':>7} {'TP ref':>7} {'dTP':>6} {'lead':>6} {'trail':>6} {'E rms':>6} {'E max':>6}")
    for l in open(path):
        r = json.loads(l); a = r['analysis']
        name = ids.get(r['id'])
        if name is None:
            name = next((k for k in ref if k.rsplit('.', 1)[0] == r['id']), None)
        rf = ref.get(name, {}); L = a.get('loudness') or {}; P = a.get('peaks') or {}; S = a.get('silence') or {}
        I = L.get('integratedLufs'); Ir = rf.get('integratedLufs')
        tp, tpr = P.get('truePeakDbtp'), db(rf.get('truePeak16x'))
        e_rms = e_max = None
        det = r.get('detail') or {}
        if det.get('energyDbfs') and rf.get('energyDbfs11025') and a.get('analysisSampleRate') == 11025:
            dv, rv = det['energyDbfs'], rf['energyDbfs11025']
            n = min(len(dv), len(rv))
            d = [dv[i] - rv[i] for i in range(n) if rv[i] > -60 and dv[i] > -60]
            if d: e_rms = math.sqrt(sum(x * x for x in d) / len(d)); e_max = max(abs(x) for x in d)
        print(f"{r['id'][:34]:34} {a['status'][:10]:10} {f(I):>7} {f(Ir):>7} {f(None if I is None or Ir is None else I - Ir):>6} {f(L.get('loudnessRangeLu')):>6} {f(rf.get('lraLu')):>6} "
              f"{f(P.get('samplePeakDbfs')):>7} {f(db(rf.get('samplePeak'))):>7} {f(tp):>7} {f(tpr):>7} {f(None if tp is None or tpr is None else tp - tpr):>6} "
              f"{f((S.get('leadingUs') or 0)/1e6 if S else None,3):>6} {f(S.get('trailingUs')/1e6 if S.get('trailingUs') is not None else None,3):>6} {f(e_rms):>6} {f(e_max):>6}")
