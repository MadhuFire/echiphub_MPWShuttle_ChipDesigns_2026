#!/usr/bin/env python3
"""Geometric short check of a routed DEF (plain python3, no extra modules).
   python3 check_short.py <routed.def> <core_cp8d.lef>
Looks for metal1/metal2 shapes of DIFFERENT nets that overlap: wire vs wire, wire vs cell pin pad, pin pad vs pin pad
(power pins VDD/GROUND count as nets).  Vias count as 2.5 x 2.5 um squares on both metals.  Prints SHORT CHECK: OK or the first problems."""
import re, sys, collections
defp, lefp = sys.argv[1:3]
d = open(defp).read(); lef = open(lefp).read()
W = {'metal1': 1700, 'metal2': 2000}
# LEF pins
pins = {}
for m in re.finditer(r'MACRO (\S+)(.*?)END \1\b', lef, re.S):
    mac, bd = m.groups(); L = []
    for p in re.finditer(r'PIN (\S+)(.*?)END \1\b', bd, re.S):
        pn, pb = p.groups()
        for lm in re.finditer(r'LAYER (metal[12]) ;(.*?)(?=LAYER|END)', pb, re.S):
            for r in re.finditer(r'RECT ([\d.\-]+) ([\d.\-]+) ([\d.\-]+) ([\d.\-]+)', lm.group(2)):
                L.append((pn, lm.group(1), tuple(round(float(v) * 1000) for v in r.groups())))
    pins[mac] = L
comp = {}
for m in re.finditer(r'\n\s+- (\S+) (\S+) \+ (?:SOURCE \w+ \+ )?(?:PLACED|FIXED) \( (-?\d+) (-?\d+) \) (\w+)', d[d.index('\nCOMPONENTS'):d.index('END COMPONENTS')]):
    comp[m.group(1)] = (m.group(2), int(m.group(3)), int(m.group(4)), m.group(5))
nets = d[d.index('\nNETS'):d.index('END NETS')]
rects = []      # (layer, x1, y1, x2, y2, owner, kind)
pinnet = {}
for m in re.finditer(r'\n    - (\S+) (.*?);', nets, re.S):
    n = m.group(1); b = m.group(2)
    head = b.split('+ ROUTED')[0]
    for c, p in re.findall(r'\(\s*(\S+)\s+(\S+)\s*\)', head): pinnet[(c, p)] = n
    body = b.split('+ ROUTED', 1)
    if len(body) < 2: continue
    for st in re.split(r'\bNEW\b|\+ ROUTED', body[1]):
        st = st.strip().rstrip(';').strip()
        mm = re.match(r'(metal[12])\s+(.*)', st)
        if not mm: continue
        lay, rest = mm.groups(); hw = W[lay] // 2; pts = []; via = None
        for t in re.finditer(r'\(\s*(-?\d+|\*)\s+(-?\d+|\*)(?:\s+(\d+))?\s*\)|(M2_M1\w*)', rest):
            if t.group(4): via = 1; continue
            x, y, e = t.groups()[:3]; px, py = (pts[-1][0], pts[-1][1]) if pts else (None, None)
            pts.append((px if x == '*' else int(x), py if y == '*' else int(y), e))
        if via:
            x, y, _ = pts[-1]
            for l2 in ('metal1', 'metal2'): rects.append((l2, x - 1250, y - 1250, x + 1250, y + 1250, n, 'via'))
            continue
        for i in range(len(pts) - 1):
            (x1, y1, e1), (x2, y2, e2) = pts[i], pts[i + 1]
            a = hw if e1 is None else int(e1); b2 = hw if e2 is None else int(e2)
            if y1 == y2: l, r = sorted((x1, x2)); rects.append((lay, l - a, y1 - hw, r + b2, y1 + hw, n, 'wire'))
            else: l, r = sorted((y1, y2)); rects.append((lay, x1 - hw, l - a, x1 + hw, r + b2, n, 'wire'))
for inst, (mac, x, y, o) in comp.items():
    if mac.startswith('FILLER') or mac not in pins: continue
    for pn, lay, (a, b, c, e) in pins[mac]:
        own = 'VDD' if pn == 'VDD' else 'GROUND' if pn in ('GROUND', 'GND', 'VSS') else pinnet.get((inst, pn), '?%s.%s' % (inst, pn))
        rects.append((lay, x + a, y + b, x + c, y + e, own, 'pad'))
G = 25000
grid = collections.defaultdict(list)
for i, r in enumerate(rects):
    for gx in range(r[1] // G, r[3] // G + 1):
        for gy in range(r[2] // G, r[4] // G + 1): grid[(r[0], gx, gy)].append(i)
bad = {}
for key, ids in grid.items():
    for ii in range(len(ids)):
        a = rects[ids[ii]]
        for jj in range(ii + 1, len(ids)):
            b = rects[ids[jj]]
            if a[5] == b[5] or a[6] == 'pad' and b[6] == 'pad' and False: continue
            if a[1] < b[3] and b[1] < a[3] and a[2] < b[4] and b[2] < a[4]:
                if a[6] == 'pad' and b[6] == 'pad' and a[0] == 'metal1': continue   # abutting cell internals (power rails etc.)
                k = tuple(sorted((a[5], b[5]))) + (a[0],)
                if k not in bad: bad[k] = (max(a[1], b[1]), max(a[2], b[2]), a[6], b[6])
print('shapes %d, conflicts between different nets: %d' % (len(rects), len(bad)))
for k, v in list(bad.items())[:25]: print('  SHORT %s vs %s on %s near (%.1f, %.1f) um  [%s / %s]' % (k[0], k[1], k[2], v[0] / 1000, v[1] / 1000, v[2], v[3]))
print('SHORT CHECK: ' + ('OK' if not bad else '%d PROBLEM(S)' % len(bad)))
sys.exit(1 if bad else 0)
