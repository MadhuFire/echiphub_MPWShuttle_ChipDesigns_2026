#!/usr/bin/env python3
"""Copy of the PDK tech LEF with a larger METAL2 spacing, for the router only (the PDK DRC deck is not changed).
Why: the router checks the metal2 WIRE edges (min gap 1.4 um) but not the 0.25 um by which a 2.5 um via pad sticks out of a 2.0 um wire,
so wire and pad end up 1.0-1.25 um apart (rule 10.1.1 needs 1.4).  A router spacing of 1.85 um (still below the 1.9 um gap of two wires on
neighbouring tracks, so no routing track is lost) keeps the extra clearance.
  python3 tools/make_lef_m2sp.py <PDK tech_cp8d.lef> <out.lef> [spacing_um=1.85]"""
import re, sys
src, out = sys.argv[1], sys.argv[2]; sp = sys.argv[3] if len(sys.argv) > 3 else '1.85'
t = open(src).read()
m = re.search(r'(LAYER metal2\b.*?)(\s+SPACING\s+)([\d.]+)(\s*;.*?END metal2)', t, re.S)
if not m: sys.exit('STOP: LAYER metal2 / SPACING not found in %s' % src)
print('metal2 SPACING %s -> %s' % (m.group(3), sp))
t = t[:m.start()] + m.group(1) + m.group(2) + sp + m.group(4) + t[m.end():]
open(out, 'w').write(t)
