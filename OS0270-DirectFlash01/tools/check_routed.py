#!/usr/bin/env python3
"""Check the ROUTED DEF (and the router's DRC file) before any further step.  Plain python3, takes seconds.
  python3 tools/check_routed.py <runs/RUN/results/routing/directflash_rt.def> <runs/RUN/results/routing/drc.rpt>
 1. drc.rpt exists and is empty (the router found no violation)
 2. the 25 signal pins are in the DEF at exactly the coordinates of 3_src/pins_alloc.tcl
 3. every signal net is routed (no unrouted net with 2+ connections)
 4. no routed wire or via lies inside a router keep-out zone (3_src/keepout_alloc.tcl)
 5. FILLER cells are present (needed for the Nwell spacing rule)
Exit code 1 on any problem; if so STOP and send me the printed output."""
import sys, re, os
here = os.path.dirname(os.path.abspath(__file__)); src = os.path.join(here, '..', 'openlane', 'project_directflash', '3_src')
args = [a for a in sys.argv[1:] if not a.startswith('--')]
defp, drcp = args[0], args[1]
pins_tcl = next((a.split('=', 1)[1] for a in sys.argv if a.startswith('--pins=')), os.path.join(src, 'pins_alloc.tcl'))
zones_tcl = next((a.split('=', 1)[1] for a in sys.argv if a.startswith('--zones=')), os.path.join(src, 'keepout_alloc.tcl'))
bad = 0
# 1  (TritonRoute writes one "violation type: ..." block per violation; an empty file or a file without such lines = clean)
if not os.path.exists(drcp): print('1. router drc.rpt: missing <<< PROBLEM'); bad += 1
else:
    txt = open(drcp).read(); nv = len(re.findall(r'^\s*violation type', txt, re.M | re.I))
    if nv == 0 and not txt.strip(): print('1. router drc.rpt: empty  OK')
    elif nv == 0: print('1. router drc.rpt: %d bytes but no "violation type" line  OK (look at it anyway: head -5)' % len(txt))
    else: print('1. router drc.rpt: %d violation(s) <<< PROBLEM' % nv); bad += 1
d = open(defp).read()
# 2
want = {}
for l in open(pins_tcl):
    m = re.match(r'place_pin -pin_name \{(.+?)\} -layer (\w+) -location \{([\d.]+) ([\d.]+)\}', l)
    if m: want[m.group(1)] = (m.group(2), round(float(m.group(3)), 3), round(float(m.group(4)), 3))
sec = d.split('\nPINS', 1)[1].split('END PINS')[0]; got = {}
for st in sec.split(';'):
    m = re.search(r'-\s+(\S+)\s', st); lay = re.search(r'\+\s+LAYER\s+(\w+)', st); fx = re.search(r'(?:FIXED|PLACED)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)', st)
    if m and lay and fx and not re.search(r'USE\s+(POWER|GROUND)', st): got[m.group(1).replace('\\', '')] = (lay.group(1), int(fx.group(1)) / 1000.0, int(fx.group(2)) / 1000.0)
diff = [k for k in want if got.get(k) != want[k]] + [k for k in got if k not in want]
print('2. signal pins: %d in DEF, %d expected, %d differ  %s' % (len(got), len(want), len(diff), 'OK' if not diff else '<<< PROBLEM: %s' % diff)); bad += bool(diff)
# 3 + 4
zones = [[float(v) for v in z.split()] for z in re.findall(r'^\s*\{([\d.\s]+)\}\s*(?:;#.*)?$', open(zones_tcl).read(), re.M)]
if not zones: print('4. keep-out file has no zones <<< PROBLEM (wrong zones file?)'); bad += 1
m1z = [[float(v) for v in z.split()] for z in re.findall(r'^\s*\{m1\s+([\d.\s]+)\}', open(zones_tcl).read(), re.M)]      # VDD finger zones: metal1 only
nets = d.split('\nNETS', 1)[1].split('END NETS')[0]
unrouted = 0; intr = []; nroute = 0
for st in nets.split(';'):
    m = re.match(r'\s*-\s+(\S+)(.*)', st, re.S)
    if not m: continue
    name, rest = m.group(1), m.group(2)
    if '+ ROUTED' not in rest:
        if len(re.findall(r'\(\s*\S+\s+\S+\s*\)', rest.split('+')[0])) >= 2: unrouted += 1
        continue
    nroute += 1
    for clause in re.split(r'\+ ROUTED|NEW', rest.split('+ USE')[0] if False else rest)[1:]:
        lm = re.match(r'\s*(metal\d)\s', clause)
        if not lm: continue
        cx = cy = None
        for px, py in re.findall(r'\(\s*(\*|-?\d+)\s+(\*|-?\d+)(?:\s+\d+)?\s*\)', clause):
            cx = cx if px == '*' else int(px) / 1000.0; cy = cy if py == '*' else int(py) / 1000.0
            for z in zones:
                if z[0] - 1.2 < cx < z[2] + 1.2 and z[1] - 1.2 < cy < z[3] + 1.2 and lm.group(1) in ('metal1', 'metal2'): intr.append((name, lm.group(1), cx, cy))
        # segment interiors: check the straight pieces between consecutive points too
        pts = []; cx = cy = None
        for px, py in re.findall(r'\(\s*(\*|-?\d+)\s+(\*|-?\d+)(?:\s+\d+)?\s*\)', clause):
            cx = cx if px == '*' else int(px) / 1000.0; cy = cy if py == '*' else int(py) / 1000.0; pts.append((cx, cy))
        for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
            for z in zones:
                if max(min(x1, x2), z[0] - 1.2) < min(max(x1, x2), z[2] + 1.2) and max(min(y1, y2), z[1] - 1.2) < min(max(y1, y2), z[3] + 1.2) and lm.group(1) in ('metal1', 'metal2'):
                    intr.append((name, lm.group(1), (x1, y1), (x2, y2)))
    for clause in re.split(r'\+ ROUTED|NEW', rest)[1:]:                                    # metal1-only zones: metal1 wires and via landings (a via has a metal1 pad)
        lm = re.match(r'\s*(metal\d)\s', clause)
        if not lm or not m1z: continue
        cx = cy = None; px0 = py0 = None
        for px, py, via in re.findall(r'\(\s*(\*|-?\d+)\s+(\*|-?\d+)(?:\s+\d+)?\s*\)(\s+[A-Za-z_]\w*)?', clause):
            cx = cx if px == '*' else int(px) / 1000.0; cy = cy if py == '*' else int(py) / 1000.0
            for z in m1z:
                pt_in = z[0] - 1.2 < cx < z[2] + 1.2 and z[1] - 1.2 < cy < z[3] + 1.2
                if via.strip() and pt_in: intr.append((name, 'via', cx, cy))
                elif lm.group(1) == 'metal1':
                    seg_in = pt_in or (px0 is not None and max(min(px0, cx), z[0] - 1.2) < min(max(px0, cx), z[2] + 1.2) and max(min(py0, cy), z[1] - 1.2) < min(max(py0, cy), z[3] + 1.2))
                    if seg_in: intr.append((name, 'metal1', cx, cy))
            px0, py0 = cx, cy
print('3. signal nets: %d routed, %d with 2+ pins but unrouted  %s' % (nroute, unrouted, 'OK' if not unrouted else '<<< PROBLEM')); bad += bool(unrouted)
print('4. keep-out zones (%d + %d metal1 finger zones): %d wire/via points inside  %s' % (len(zones), len(m1z), len(intr), 'OK' if not intr else '<<< PROBLEM: first: %s' % intr[:3])); bad += bool(intr)
nf = len(re.findall(r'-\s+FILLER\S*\s+FILLER\d', d)) + len(re.findall(r'-\s+\S*FILLER\S*\s+FILLER\d', d))
nfill = len(re.findall(r'^\s*-\s+\S+\s+FILLER\d\b', d, re.M))
print('5. filler cells in the DEF: %d  %s' % (nfill, 'OK' if nfill > 0 else '<<< PROBLEM (none)')); bad += (nfill == 0)
print('ROUTED DEF CHECK:', 'ALL OK' if not bad else '%d PROBLEM(S)' % bad); sys.exit(1 if bad else 0)
