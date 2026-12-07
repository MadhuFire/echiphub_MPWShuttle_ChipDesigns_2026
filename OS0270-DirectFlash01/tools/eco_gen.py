#!/usr/bin/env python3
"""ECO helper: fix the few DRC violations the router left, by re-routing ONLY the nets around them.  Plain python3 (no extra modules).
  python3 tools/eco_gen.py <routed.def> <drc.rpt> <core_cp8d.lef> <out_dir> [margin_um=4]
Writes into <out_dir>:
  eco_rip.txt   nets whose wiring is removed (every net named in drc.rpt, plus every net with metal1/metal2 within <margin_um> of a violation; clock nets are never ripped)
  eco_obs.txt   temporary obstructions: all OTHER wiring (metal1, metal2, vias) + metal1 over the cell bodies (so a new via never lands on poly)
The OpenROAD script (eco_route.tcl, written here too) removes the rip nets, creates the obstructions, routes, deletes the obstructions again."""
import re, sys, os

defp, drcp, lefp, out = sys.argv[1:5]
margin = int(float(sys.argv[5]) * 1000) if len(sys.argv) > 5 else 4000
# nets whose wiring spans more than this (um, in x or y) are kept frozen in the first, minimal ECO; ECO_MAXSPAN=100000 re-routes them too
maxspan = int(float(os.environ.get('ECO_MAXSPAN', '100000' if drcp.endswith('.lyrdb') else '300')) * 1000)
m2grow = int(os.environ.get('ECO_M2_GROW', '250' if drcp.endswith('.lyrdb') else '0'))   # DBU: frozen metal2 is blocked this much wider, so new wires keep extra clearance
os.makedirs(out, exist_ok=True)
W = {'metal1': 1700, 'metal2': 2000}

# ---- violations
txt = open(drcp).read()
viol = []
LY = drcp.endswith('.lyrdb')      # KLayout core-DRC report (PDK rules) instead of the router's drc.rpt
if LY:
    for v in re.findall(r'<value>[^:<]*:\s*(.*?)</value>', txt):
        nums = [float(x) for x in re.findall(r'-?\d+\.?\d*', v)]
        xs, ys = nums[0::2], nums[1::2]
        if xs and ys: viol.append(([], (round(min(xs) * 1000) - margin, round(min(ys) * 1000) - margin, round(max(xs) * 1000) + margin, round(max(ys) * 1000) + margin)))
for blk in re.split(r'\n?\s*violation type:', txt)[1:]:
    srcs = re.findall(r'net:(\S+)', blk)
    m = re.search(r'bbox\s*=\s*\(\s*([\d.\-]+),\s*([\d.\-]+)\s*\)\s*-\s*\(\s*([\d.\-]+),\s*([\d.\-]+)\s*\)', blk)
    if not m: continue
    x1, y1, x2, y2 = [round(float(v) * 1000) for v in m.groups()]
    viol.append((srcs, (x1 - margin, y1 - margin, x2 + margin, y2 + margin)))
if not viol: sys.exit('STOP: no violation found in %s (nothing to fix)' % drcp)
print('violations read: %d' % len(viol))

# ---- nets and their metal rectangles
d = open(defp).read()
nets_txt = d.split('\nNETS', 1)[1].split('END NETS')[0]
rects = {}      # net -> list of (tag, x1, y1, x2, y2)   tag: m1 m2 cut
for blk in re.split(r'\n    - ', nets_txt)[1:]:
    name = blk.split(' ', 1)[0]
    body = blk.split('+ ROUTED', 1)
    L = []
    if len(body) == 2:
        for stmt in re.split(r'\bNEW\b|\+ ROUTED', body[1]):
            stmt = stmt.strip().rstrip(';').strip()
            m = re.match(r'(metal[12])\s+(.*)', stmt)
            if not m: continue
            lay, rest = m.group(1), m.group(2); hw = W[lay] // 2; tag = 'm1' if lay == 'metal1' else 'm2'
            pts = []; via = None
            for t in re.finditer(r'\(\s*(-?\d+|\*)\s+(-?\d+|\*)(?:\s+(\d+))?\s*\)|(M2_M1\w*)', rest):
                if t.group(4): via = t.group(4); continue
                x, y, e = t.groups()[:3]
                px, py = (pts[-1][0], pts[-1][1]) if pts else (None, None)
                pts.append((px if x == '*' else int(x), py if y == '*' else int(y), e))
            if via:
                x, y, _ = pts[-1]
                L += [('m1', x - 1250, y - 1250, x + 1250, y + 1250), ('m2', x - 1250, y - 1250, x + 1250, y + 1250),
                      ('cut', x - 750, y - 750, x + 750, y + 750)]
                continue
            for i in range(len(pts) - 1):
                (x1, y1, e1), (x2, y2, e2) = pts[i], pts[i + 1]
                a = hw if e1 is None else int(e1); b = hw if e2 is None else int(e2)
                if y1 == y2:
                    l, r = (x1, x2) if x1 <= x2 else (x2, x1); ea, eb = (a, b) if x1 <= x2 else (b, a)
                    L.append((tag, l - ea, y1 - hw, r + eb, y1 + hw))
                else:
                    l, r = (y1, y2) if y1 <= y2 else (y2, y1); ea, eb = (a, b) if y1 <= y2 else (b, a)
                    L.append((tag, x1 - hw, l - ea, x1 + hw, r + eb))
    rects[name] = L
print('nets read: %d, with wiring: %d' % (len(rects), sum(1 for v in rects.values() if v)))

# ---- rip set
# clock nets stay frozen unless ECO_CLOCK=1 (then the clknet_* nets of the violation window may be re-routed; the clk input net itself never)
def is_clock(n): return n == 'clk' or n.startswith('clk_') or (n.startswith('clknet_') and not os.environ.get('ECO_CLOCK'))
def span(n):
    L = rects.get(n) or []
    if not L: return 0
    return max(max(r[3] for r in L) - min(r[1] for r in L), max(r[4] for r in L) - min(r[2] for r in L))
def ok(n): return not is_clock(n) and n in rects and span(n) <= maxspan
rip = set()
for srcs, bb in viol:
    for n in srcs:
        if ok(n): rip.add(n)
        elif not is_clock(n): print('note: net %s spans %.0f um: kept frozen (ECO_MAXSPAN=%.0f). If violations remain, repeat with ECO_MAXSPAN=100000' % (n, span(n) / 1000, maxspan / 1000))
    for n, L in rects.items():
        if not ok(n) or n in rip: continue
        if any(t != 'cut' and x1 < bb[2] and x2 > bb[0] and y1 < bb[3] and y2 > bb[1] for t, x1, y1, x2, y2 in L): rip.add(n)
# nets OpenROAD refuses to re-read (it reports "pin not visited" for them): scripts/40_eco_reroute.sh collects them in eco_extra_rip.txt; they are re-routed too
un = {n.replace('\\', ''): n for n in rects}
xf = os.path.join(out, 'eco_extra_rip.txt')
if os.path.exists(xf):
    for l in open(xf):
        l = l.strip()
        if l and l in un and not is_clock(un[l]): rip.add(un[l])
        elif l: print('note: extra net %s not found in the DEF (or is a clock net): skipped' % l)
if not rip: sys.exit('STOP: nothing to rip')
print('nets to re-route: %d  %s' % (len(rip), ' '.join(sorted(rip))))
open(os.path.join(out, 'eco_rip.txt'), 'w').write('\n'.join(sorted(n.replace('\\', '') for n in rip)) + '\n')

# ---- metal1 over the cell bodies minus a halo around every signal pin (pure-python rectangle subtraction, per row)
lef = open(lefp).read(); pins = {}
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
halos = []
for m in re.finditer(r'- (\S+) (\S+) \+ (?:SOURCE \w+ \+ )?(?:PLACED|FIXED) \( (-?\d+) (-?\d+) \) (\w+)', comps):
    inst, mac, x, y, o = m.groups(); x = int(x); y = int(y)
    if o != 'N': sys.exit('STOP: component %s has orientation %s (this tool handles N only)' % (inst, o))
    for r in pins.get(mac, []):
        halos.append((x + r[0] - 1300, y + r[1] - 1300, x + r[2] + 1300, y + r[3] + 1300))
obs = []
rb = [r for n in rip for r in rects[n]]
BX = (min(r[1] for r in rb) - 60000, min(r[2] for r in rb) - 60000, max(r[3] for r in rb) + 60000, max(r[4] for r in rb) + 60000)
for m in re.finditer(r'ROW \S+ CORE (\d+) (\d+) N DO (\d+) BY 1 STEP (\d+)', d):
    x0, y0, n, s = map(int, m.groups()); xa, xb = max(x0, BX[0]), min(x0 + n * s, BX[2]); ya, yb = max(y0 + 3500, BX[1]), min(y0 + 21850, BX[3])
    if xb <= xa or yb <= ya: continue
    hs = [h for h in halos if h[1] < yb and h[3] > ya and h[0] < xb and h[2] > xa]
    ys = sorted({ya, yb} | {min(max(h[1], ya), yb) for h in hs} | {min(max(h[3], ya), yb) for h in hs})
    for y1, y2 in zip(ys, ys[1:]):
        if y2 <= y1: continue
        iv = sorted((max(h[0], xa), min(h[2], xb)) for h in hs if h[1] <= y1 and h[3] >= y2)
        cur = xa
        for a, b in iv:
            if a > cur: obs.append(('m1', cur, y1, a, y2))
            cur = max(cur, b)
        if cur < xb: obs.append(('m1', cur, y1, xb, y2))
nbody = len(obs)
for n, L in rects.items():
    if n in rip: continue
    obs += [(t, x1 - m2grow, y1 - m2grow, x2 + m2grow, y2 + m2grow) if t == 'm2' else (t, x1, y1, x2, y2) for t, x1, y1, x2, y2 in L]
with open(os.path.join(out, 'eco_obs.txt'), 'w') as f:
    for t, x1, y1, x2, y2 in obs: f.write('%s %d %d %d %d\n' % (t, x1, y1, x2, y2))
print('obstruction rectangles: %d (cell-body metal1: %d, other nets: %d)' % (len(obs), nbody, len(obs) - nbody))
