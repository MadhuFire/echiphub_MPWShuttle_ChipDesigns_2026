#!/usr/bin/env python3
"""Check the power-ring position BEFORE placement and routing (takes seconds, plain python3, no OpenROAD needed).
  python3 tools/check_pdn.py <.../runs/RUN/results/floorplan/directflash_pdn.def>
The two bottom core rails (metal1, 30 um wide) must be where chip/geometry.json says: the router keep-out zones and the chip assembly are built on them.
Exit code 1 if anything differs (then do NOT continue: tell me the printed numbers)."""
import sys, re, os, json
here = os.path.dirname(os.path.abspath(__file__))
G = json.load(open(os.path.join(here, '..', 'chip', 'geometry.json')))
defp = sys.argv[1]; relax_die = '--any-die' in sys.argv       # --any-die: only for tests on other designs
d = open(defp).read(); ORGX, ORGY = G['orgx'], G['orgy']; bad = 0
m = re.search(r'DIEAREA\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)', d)
die = [int(v) / 1000.0 for v in m.groups()]
print('DIEAREA (um): %s   expected 0 0 %g %g' % (die, G['die_x'], G['die_y']))
if not relax_die and die != [0, 0, G['die_x'], G['die_y']]: print('<<< DIE AREA DIFFERS'); bad += 1
sn = d.split('SPECIALNETS', 1)[1].split('END SPECIALNETS')[0]
rails = {}
for net in re.split(r'\n\s*-\s+', sn)[1:]:
    name = net.split()[0]
    for lay, w, x1, y1, x2, y2 in re.findall(r'(metal\d)\s+(\d+)\s+\+\s+SHAPE\s+\w+\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(\*|-?\d+)\s+(\*|-?\d+)\s*\)', net):
        w = int(w) / 1000.0
        if w < 29 or lay != 'metal1': continue
        x1 = int(x1) / 1000.0; y1 = int(y1) / 1000.0; x2 = x1 if x2 == '*' else int(x2) / 1000.0; y2 = y1 if y2 == '*' else int(y2) / 1000.0
        if abs(y1 - y2) < 1e-6: rails.setdefault(name, []).append((y1 + ORGY, w, min(x1, x2) + ORGX, max(x1, x2) + ORGX))
RC = G['core_rails_bottom_chip_y']
for nm, key in (('VDD', 'vdd_centre'), ('GROUND', 'gnd_centre')):
    r = min(rails[nm]); ok = abs(r[0] - RC[key]) < 0.5 and abs(r[1] - RC['width']) < 0.5
    print('%-6s bottom rail: centre y (chip) %.2f  width %.1f  x %.1f..%.1f   expected centre %.1f width %.1f   %s' % (nm, r[0], r[1], r[2], r[3], RC[key], RC['width'], 'OK' if ok else '<<< DIFFERS'))
    bad += (not ok)
    for xs in G['gnd_straps_x'] if nm == 'GROUND' else G['vdd_straps_x']:
        inside = r[2] <= xs[0] and xs[1] <= r[3]; print('       strap x %s inside the rail: %s' % (xs, 'yes' if inside else '<<< NO')); bad += (not inside)
if G.get('vdd_mode') == 'fingers':      # no core VDD ring at assembly: every VDD rail end gets a finger -> rail y and ends must be where the router keep-out zones (finger zones) assume
    llx, lly, urx, ury = G['core_area_die']; want_y = []; k = 0
    while lly + 25.35 + 50.7 * k <= ury + 0.01: want_y.append(round(lly + 25.35 + 50.7 * k, 2)); k += 1
    vr = []
    for net in re.split(r'\n\s*-\s+', sn)[1:]:
        if net.split()[0] != 'VDD': continue
        for lay, w, x1, y1, x2, y2 in re.findall(r'(metal\d)\s+(\d+)\s+\+\s+SHAPE\s+FOLLOWPIN\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(\*|-?\d+)\s+(\*|-?\d+)\s*\)', net):
            if lay == 'metal1' and int(w) < 10000: vr.append((int(y1) / 1000.0, int(x1) / 1000.0, int(x2) / 1000.0))
    got_y = sorted(round(v[0], 2) for v in vr)
    ok_y = len(got_y) == len(want_y) and all(abs(a - b) < 0.5 for a, b in zip(got_y, want_y))
    ok_x = bool(vr) and all(abs(v[1] - (llx - 93)) < 0.5 and abs(v[2] - (urx + 93)) < 0.5 for v in vr)
    print('VDD rails (fingers mode): %d in the DEF, %d expected (y %s ... %s, expected %s ... %s)  %s' % (len(got_y), len(want_y), got_y[:1], got_y[-1:], want_y[:1], want_y[-1:], 'OK' if ok_y else '<<< DIFFERS'))
    print('VDD rail ends x: %s  expected %.1f .. %.1f  %s' % ((round(min(v[1] for v in vr), 1), round(max(v[2] for v in vr), 1)) if vr else None, llx - 93, urx + 93, 'OK' if ok_x else '<<< DIFFERS'))
    bad += (not ok_y) + (not ok_x)
print('PDN check:', 'ALL OK' if not bad else '%d PROBLEM(S)' % bad); sys.exit(1 if bad else 0)
