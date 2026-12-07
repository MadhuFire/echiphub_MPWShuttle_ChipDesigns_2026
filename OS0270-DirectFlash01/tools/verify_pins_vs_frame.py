#!/usr/bin/env python3
"""Independent check of 3_src/pins_alloc.tcl and 3_src/keepout_alloc.tcl against the REAL frame GDS and chip/geometry.json.
  python3 tools/verify_pins_vs_frame.py <frame5mmx5mm.gds>      (in the VM:  klayout -b -r tools/verify_pins_vs_frame.py -rd frame=<gds>)
For every pin: it is on the die edge, on a routing track, and its 2.4 um square overlaps (>= 0.6 um; PAD6 and PAD28 are 0.7 um: the assembly adds a landing block there) the port bar of exactly one pad on that side,
and that pad is the one geometry.json names for the signal.  Keep-out zones must not contain a pin.  Exit code 1 on any problem."""
import sys, os, re, json
here = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else 'tools'
sys.path.insert(0, here)
import padlib
g = globals()
frame = g.get('frame') or next((a for a in sys.argv[1:] if a.endswith('.gds')), None)
assert frame, 'usage: verify_pins_vs_frame.py <frame5mmx5mm.gds>'
G = json.load(open(os.path.join(here, '..', 'chip', 'geometry.json')))
src = os.path.join(here, '..', 'openlane', 'project_directflash', '3_src')
ORGX, ORGY, DX, DY = G['orgx'], G['orgy'], G['die_x'], G['die_y']
L, fr = padlib.load(frame); dbu = L.dbu; pads = padlib.pad_table(L, fr)
want = {v: int(k) for k, v in G['signals'].items()}; bad = 0; seen = set(); pins = []
for l in open(os.path.join(src, 'pins_alloc.tcl')):
    m = re.match(r'place_pin -pin_name \{(.+?)\} -layer (\w+) -location \{([\d.]+) ([\d.]+)\} -pin_size \{([\d.]+) ([\d.]+)\}', l)
    if not m: continue
    sig, layer, x, y, w = m.group(1), m.group(2), float(m.group(3)), float(m.group(4)), float(m.group(5))
    sd = 'bottom' if (layer == 'metal2' and y == 0.0) else 'top' if (layer == 'metal2' and y == DY) else 'left' if (layer == 'metal1' and x == 0.0) else 'right' if (layer == 'metal1' and x == DX) else None
    along = x if sd in ('bottom', 'top') else y
    pitch, off = (3.9, 1.95) if sd in ('bottom', 'top') else (3.7, 0.0)
    on_track = sd is not None and abs((along - off) / pitch - round((along - off) / pitch)) < 1e-6
    hits = []
    for k, p in pads.items():
        if p['side'] != sd: continue
        bb = p['bar']
        lo, hi = ((bb.left, bb.right) if sd in ('bottom', 'top') else (bb.bottom, bb.top))
        lo = lo * dbu - (ORGX if sd in ('bottom', 'top') else ORGY); hi = hi * dbu - (ORGX if sd in ('bottom', 'top') else ORGY)
        ov = min(hi, along + w / 2) - max(lo, along - w / 2)
        if ov > 0: hits.append((k, p['cell'], ov))
    ok = on_track and len(hits) == 1 and hits[0][2] >= 0.6 and want.get(sig) == hits[0][0] and (sig in G['inputs']) == (hits[0][1] == 'SPAD00')
    seen.add(sig); pins.append((sig, x, y))
    print('%-14s (%8.2f,%8.2f) %s %-6s -> %s %s' % (sig, x, y, layer, sd, ['PAD%d %s overlap %.2f um' % h for h in hits] or 'NO PAD BAR', 'OK' if ok else '<<< PROBLEM'))
    bad += (not ok)
if seen != set(want): print('signals missing / extra:', sorted(set(want) ^ seen)); bad += 1
# keep-out zones must not contain a pin, and must contain the ID block and straps (die coordinates)
txt = open(os.path.join(src, 'keepout_alloc.tcl')).read()
zones = [[float(v) for v in z.split()] for z in re.findall(r'^\s*\{([\d.\s]+)\}\s*(?:;#.*)?$', txt, re.M)]
idb = G['id_block']; id_in_die = (idb['x'] + idb['w'] + 10 > G['orgx'] and idb['y'] + idb['h'] + 5 > G['orgy'] and idb['x'] - 10 < G['orgx'] + G['die_x'] and idb['y'] - 15 < G['orgy'] + G['die_y'])
want_z = 4 + (1 if id_in_die else 0)
if len(zones) != want_z: print('expected %d keep-out zones (%d strap places%s), found %d <<< PROBLEM' % (want_z, 4, ' + ID block' if id_in_die else '; the ID block is outside the die', len(zones))); bad += 1
for z in zones:
    for s, x, y in pins:
        if z[0] - 1.2 < x < z[2] + 1.2 and z[1] - 1.2 < y < z[3] + 1.2: print('pin %s inside keep-out %s <<< PROBLEM' % (s, z)); bad += 1
m1z = [[float(v) for v in z.split()] for z in re.findall(r'^\s*\{m1\s+([\d.\s]+)\}', txt, re.M)]
if G.get('vdd_mode') == 'fingers':
    import padlib as _pl
    want_f = _pl.finger_zones(G, [(x, y) for _, x, y in pins])
    if len(m1z) != len(want_f) or any(abs(a - b) > 0.01 for z, (_, _, w) in zip(m1z, want_f) for a, b in zip(z, w)):
        print('metal1 finger zones in keepout_alloc.tcl (%d) differ from geometry.json (%d) <<< PROBLEM (run tools/gen_pins.py)' % (len(m1z), len(want_f))); bad += 1
    for z in m1z:
        for s_, x, y in pins:
            if z[0] - 1.2 < x < z[2] + 1.2 and z[1] - 1.2 < y < z[3] + 1.2: print('pin %s inside finger zone %s <<< PROBLEM' % (s_, z)); bad += 1
print('%d pins checked, %d keep-out zones + %d metal1 finger zones, %d problems' % (len(pins), len(zones), len(m1z), bad)); sys.exit(1 if bad else 0)
