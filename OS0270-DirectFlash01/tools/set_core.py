#!/usr/bin/env python3
"""Switch the core size between the two layouts (edits chip/geometry.json and openlane/project_directflash/config.json, then run tools/gen_pins.py):
  python3 tools/set_core.py wide     core ~4075 x 4132 um (163 rows), outer power ring 32 um (left), 34 um (bottom), 18 um (top) from the pad ring (top and sides now similar); right side 77 um because pin f1_clk (PAD11, x=4303.65) must stay clear of the ring   (default of this pack)
  python3 tools/set_core.py ring | fingers   VDD supply of the core at assembly (default fingers: NO core VDD ring, the VDD rail ends are joined to the frame VDD ring by metal1 fingers)
  python3 tools/set_core.py small    core 3900 x 3900 um (235 um margin) = the layout of MiniCalc01 (submitted, DRC 0 / LVS match)
The rail numbers are what OpenROAD should produce (core corner snapped UP to the site grid 3.9 x 25.35 um; core_offsets 30, ring width 30, spacing 3).
After the floorplan + PDN run, tools/check_pdn.py checks them against the real DEF; tools/sync_geometry.py corrects them if OpenROAD snapped differently."""
import json, os, re, sys
here = os.path.dirname(os.path.abspath(__file__)); gp = os.path.join(here, '..', 'chip', 'geometry.json'); cp = os.path.join(here, '..', 'openlane', 'project_directflash', 'config.json')
mode = sys.argv[1] if len(sys.argv) > 1 else ''
if mode in ('ring', 'fingers'):      # power: 'fingers' = no core VDD ring, VDD from the frame ring (default); 'ring' = core VDD ring + 2 VDD straps (assembly only; the routing is the same)
    G = json.load(open(gp)); G['vdd_mode'] = mode; json.dump(G, open(gp, 'w'), indent=1); print('vdd_mode = %s  (assembly: tools/assemble_chip.py; run gen_pins.py + install again only if you are still before routing)' % mode); sys.exit(0)
MODES = {   # cfg = CORE_AREA string for OpenLane; die = expected snapped core (die um); gnd/vdd = bottom ring rail centres (chip y)
    'small': dict(cfg='235 235 4135 4135', die=[235.0, 235.0, 4135.0, 4135.0], gnd=523.0, vdd=490.0),
    'wide':  dict(cfg='124 126 4203 4262', die=[124.8, 126.75, 4200.3, 4258.8], gnd=396.25, vdd=363.25),
}
if mode not in MODES: sys.exit(__doc__)
m = MODES[mode]; G = json.load(open(gp))
G['core_area_die'] = m['die']; G['core_rails_bottom_chip_y'].update(gnd_centre=m['gnd'], vdd_centre=m['vdd'])
json.dump(G, open(gp, 'w'), indent=1)
c = open(cp).read(); c2, n = re.subn(r'("CORE_AREA"\s*:\s*")[^"]*(")', r'\g<1>%s\g<2>' % m['cfg'], c); assert n == 1
open(cp, 'w').write(c2)
print('core mode: %s   CORE_AREA %s   bottom rails (chip y): VDD %.2f  GROUND %.2f' % (mode, m['cfg'], m['vdd'], m['gnd']))
print('next: klayout -b -r tools/gen_pins.py -rd frame=chip/frame5mmx5mm.gds   (regenerates the router keep-out zones)')
