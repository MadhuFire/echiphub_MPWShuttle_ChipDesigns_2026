#!/usr/bin/env python3
"""After the floorplan + PDN step: read the REAL power-ring position from the PDN DEF and write it into chip/geometry.json (the two bottom rail centres and the core area: corners from the rail ends and rows).
  python3 tools/sync_geometry.py <.../runs/RUN/results/floorplan/directflash_pdn.def>
Then run tools/gen_pins.py and copy 3_src/keepout_alloc.tcl to the installed project (scripts/sync_geometry.sh does all of it)."""
import sys, os, re, json
here = os.path.dirname(os.path.abspath(__file__)); gp = os.path.join(here, '..', 'chip', 'geometry.json'); G = json.load(open(gp))
d = open(sys.argv[1]).read(); ORGY = G['orgy']
sn = d.split('SPECIALNETS', 1)[1].split('END SPECIALNETS')[0]; rails = {}
for net in re.split(r'\n\s*-\s+', sn)[1:]:
    name = net.split()[0]
    for lay, w, x1, y1, x2, y2 in re.findall(r'(metal\d)\s+(\d+)\s+\+\s+SHAPE\s+\w+\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(\*|-?\d+)\s+(\*|-?\d+)\s*\)', net):
        w = int(w) / 1000.0
        if w < 29 or lay != 'metal1': continue
        y1 = int(y1) / 1000.0; y2 = y1 if y2 == '*' else int(y2) / 1000.0
        if abs(y1 - y2) < 1e-6: rails.setdefault(name, []).append((y1 + ORGY, w))
vdd = min(rails['VDD']); gnd = min(rails['GROUND']); assert abs(vdd[1] - 30) < 0.5 and abs(gnd[1] - 30) < 0.5 and vdd[0] < gnd[0]
print('real bottom rails (chip y): VDD %.2f GROUND %.2f   (geometry.json had VDD %.2f GROUND %.2f)' % (vdd[0], gnd[0], G['core_rails_bottom_chip_y']['vdd_centre'], G['core_rails_bottom_chip_y']['gnd_centre']))
# the core corners from the 7 um follow-pin rails: VDD rails = top edge of every kept row (core bottom = lowest VDD rail - 25.35, core top = highest VDD rail), GROUND rail ends = core edge -+ 60
vy, gx1, gx2 = [], [], []
for net in re.split(r'\n\s*-\s+', sn)[1:]:
    name = net.split()[0]
    for lay, w, x1, y1, x2, y2 in re.findall(r'(metal\d)\s+(\d+)\s+\+\s+SHAPE\s+FOLLOWPIN\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(\*|-?\d+)\s+(\*|-?\d+)\s*\)', net):
        if lay != 'metal1': continue
        if name == 'VDD': vy.append(int(y1) / 1000.0)
        elif name == 'GROUND': gx1.append(int(x1) / 1000.0); gx2.append(int(x2) / 1000.0)
if vy and gx1:
    new = [round(min(gx1) + 60, 3), round(min(vy) - 25.35, 3), round(max(gx2) - 60, 3), round(max(vy), 3)]
    print('core area from the real rails (die um): %s   (geometry.json had %s)' % (new, G['core_area_die'])); G['core_area_die'] = new
G['core_rails_bottom_chip_y'].update(vdd_centre=round(vdd[0], 3), gnd_centre=round(gnd[0], 3)); json.dump(G, open(gp, 'w'), indent=1); print('geometry.json updated')
