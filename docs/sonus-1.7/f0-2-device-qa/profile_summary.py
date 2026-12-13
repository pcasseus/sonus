"""CPU (% of one core), memory and thermal from the device sampler."""
import sys, glob
for p in sorted(glob.glob(sys.argv[1] + '/*.samples.txt')):
    rows = []
    for l in open(p):
        f = l.split()
        if len(f) == 8 and f[0].isdigit() and f[1] != '0':
            rows.append([int(x) if x.lstrip('-').isdigit() else 0 for x in f])
    if len(rows) < 3: continue
    busy = []
    dec = []
    for a, b in zip(rows, rows[1:]):
        dt = (b[0] - a[0]) / 1000
        if dt <= 0 or b[1] != a[1]: continue
        busy.append((b[2] - a[2]) / 100 / dt * 100); dec.append(max(0, b[3] - a[3]) / 100 / dt * 100)
    active = [x for x in busy if x > 20]
    print(f"{p.split(chr(92))[-1].split('/')[-1]:42} proc CPU med(active) {sorted(active)[len(active)//2] if active else 0:5.0f}% max {max(busy):5.0f}%  decodeThreads max {max(dec):5.0f}%  "
          f"RSS max {max(r[4] for r in rows)/1024:6.0f} MB  VmHWM {max(r[5] for r in rows)/1024:6.0f} MB  thermal max {max(r[6] for r in rows)}  batt {min(r[7] for r in rows)/10:.1f}-{max(r[7] for r in rows)/10:.1f} C")
