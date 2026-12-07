#!/usr/bin/env python3
"""Router blockage file: metal1 over the cell bodies (poly lies underneath), minus a halo around every signal pin.
With it the router cannot put a via on a cell body, which is what the PDK rule 9.4.1 (via to poly >= 1.0 um) checks.
  python3 tools/gen_body_obs.py <placed DEF (runs/RUN/results/cts/directflash_plcts.def)> <core_cp8d.lef> <out body_obs.txt>
Plain python3, a few seconds.  Each output line:  m1 x1 y1 x2 y2   (DEF units, 1000 per um)"""
import re, sys
defp, lefp, out = sys.argv[1:4]
d = open(defp).read(); lef = open(lefp).read(); pins = {}
for m in re.finditer(r'MACRO (\S+)(.*?)END \1\b', lef, re.S):
    name, bd = m.groups(); rs = []
    for p in re.finditer(r'PIN (\S+)(.*?)END \1\b', bd, re.S):
        pn, pb = p.groups()
        if pn in ('VDD', 'GROUND', 'VSS', 'GND'): continue
        for lm in re.finditer(r'LAYER metal1 ;(.*?)(?=LAYER|END)', pb, re.S):
            for r in re.finditer(r'RECT ([\d.\-]+) ([\d.\-]+) ([\d.\-]+) ([\d.\-]+)', lm.group(1)):
                rs.append(tuple(round(float(v) * 1000) for v in r.groups()))
    pins[name] = rs
comps = d.split('\nCOMPONENTS', 1)[1].split('END COMPONENTS')[0]
halos = []; ncell = 0
for m in re.finditer(r'- (\S+) (\S+) \+ (?:SOURCE \w+ \+ )?(?:PLACED|FIXED) \( (-?\d+) (-?\d+) \) (\w+)', comps):
    inst, mac, x, y, o = m.groups(); x = int(x); y = int(y)
    if o != 'N': sys.exit('STOP: component %s has orientation %s (this tool handles N only)' % (inst, o))
    ncell += 1
    for r in pins.get(mac, []): halos.append((x + r[0] - 1300, y + r[1] - 1300, x + r[2] + 1300, y + r[3] + 1300))
n = 0
with open(out, 'w') as f:
    for m in re.finditer(r'ROW \S+ CORE (\d+) (\d+) N DO (\d+) BY 1 STEP (\d+)', d):
        x0, y0, cnt, s = map(int, m.groups()); xa, xb = x0, x0 + cnt * s; ya, yb = y0 + 3500, y0 + 21850
        hs = [h for h in halos if h[1] < yb and h[3] > ya and h[0] < xb and h[2] > xa]
        ys = sorted({ya, yb} | {min(max(h[1], ya), yb) for h in hs} | {min(max(h[3], ya), yb) for h in hs})
        for y1, y2 in zip(ys, ys[1:]):
            if y2 <= y1: continue
            iv = sorted((max(h[0], xa), min(h[2], xb)) for h in hs if h[1] <= y1 and h[3] >= y2); cur = xa
            for a, b in iv:
                if a > cur: f.write('m1 %d %d %d %d\n' % (cur, y1, a, y2)); n += 1
                cur = max(cur, b)
            if cur < xb: f.write('m1 %d %d %d %d\n' % (cur, y1, xb, y2)); n += 1
print('cells %d, body blockage rectangles %d -> %s' % (ncell, n, out))
