import json, sys
fx = {f['file'][:-5]: f for f in json.load(open('C:/Projects/Sonus/test_runs/2026-12-13-f02-flac-investigation/fixtures/FIXTURES.json'))}
known = {'G1-flac-44k16': (10584000, 2584, 44100), 'G2-flac-48k24': (11520000, 2813, 48000), 'E3-truncated': (None, None, 44100)}
for path in sys.argv[1:]:
    print('==', path.split('/')[-1])
    print(f"{'id':34} {'status':10} {'decoder':26} {'frames':>9} {'expect':>9} {'missing':>7} {'units':>5} {'flacFr':>6} {'lastInUs':>10} {'lastOutUs':>10} {'eosFr':>5} {'lastOutFr':>9} {'gaps':>4}")
    for line in open(path):
        r = json.loads(line); a = r['analysis']; c = a.get('completeness') or {}; t = c.get('trace') or {}
        if r['id'] in fx: exp, ff, rate = fx[r['id']]['frames'], fx[r['id']]['flacFrames'], fx[r['id']]['sampleRate']
        else: exp, ff, rate = known.get(r['id'], (None, None, 0))
        fr = r.get('inputFrames')
        miss = '' if exp is None or fr is None else exp - fr
        dec = (a.get('source') or {}).get('decoderName') or (a.get('failure') or {}).get('code')
        print(f"{r['id']:34} {a['status']:10} {str(dec):26} {str(fr):>9} {str(exp):>9} {str(miss):>7} {str(t.get('inputUnits')):>5} {str(ff):>6} {str(t.get('lastInputTimeUs')):>10} {str(t.get('lastOutputTimeUs')):>10} {str(t.get('endOfStreamFrames')):>5} {str(t.get('lastOutputFrames')):>9} {str(t.get('timestampGaps')):>4}")
