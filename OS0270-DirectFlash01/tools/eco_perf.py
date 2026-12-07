#!/usr/bin/env python3
"""Timing ECO for DirectFlash01 (plain python3, no extra modules).
   python3 eco_perf.py <routed.def> <core_cp8d.lef> <routing_dir_with_netlists> <out_dir>

Problem (post-route STA): net _0523_ (= !r2, the synchronised reset) has 204 loads on one INVR00 (4.3 pF),
and net _1717_ (mux output) has 56 loads on one MX2100 (2.9 pF).
Fix: * delete the INVR00 _3328_, drive the 204 reset loads from 4 INVR03 (one per spatial cluster, input r2)
     * add a second MX2100 (same D0/D1/S) for the left half of the 56 loads of _1717_.
Writes into <out_dir>: directflash_rt_perf_in.def (new cells + new connectivity; the OLD wiring of the changed nets is
still in it and is removed by the ECO router), directflash_rt_sim.v / directflash_rt_pwr.v (edited copies),
eco_perf_drc.rpt (a fake report that names the nets to re-route for tools/eco_gen.py).  Nothing in the run folder is changed."""
import re, sys, os, collections

defp, lefp, rdir, out = sys.argv[1:5]
os.makedirs(out, exist_ok=True)
SITE = 3900
d = open(defp).read()

# ---------------- LEF widths (sites)
lef = open(lefp).read()
WID = {}
for m in re.finditer(r'MACRO (\S+)(.*?)END \1\b', lef, re.S):
    s = re.search(r'SIZE ([\d.]+) BY ([\d.]+)', m.group(2))
    if s: WID[m.group(1)] = round(float(s.group(1)) * 1000 / SITE)
for k in ('INVR03', 'MX2100', 'INVR00', 'FILLER1', 'FILLER6'): assert k in WID, k
print('widths (sites): INVR03 %d MX2100 %d INVR00 %d FILLER1 %d FILLER6 %d' % tuple(WID[k] for k in ('INVR03', 'MX2100', 'INVR00', 'FILLER1', 'FILLER6')))

# ---------------- rows, components
rows = {}
for m in re.finditer(r'\nROW \S+ CORE (\d+) (\d+) N DO (\d+) BY 1 STEP (\d+)', d):
    x0, y0, n, s = map(int, m.groups()); assert s == SITE; rows[y0] = (x0, n)
cs = d.index('\nCOMPONENTS'); ce = d.index('END COMPONENTS')
comp_hdr_end = d.index('\n', cs + 1)
comp_txt = d[comp_hdr_end:ce]
comps = collections.OrderedDict()   # name -> [macro, x, y, rawline]
for line in comp_txt.split('\n'):
    m = re.match(r'\s+- (\S+) (\S+) \+ (?:SOURCE \w+ \+ )?PLACED \( (-?\d+) (-?\d+) \) N ;\s*$', line)
    if m: comps[m.group(1)] = [m.group(2), int(m.group(3)), int(m.group(4)), line]
    elif line.strip(): sys.exit('STOP: unparsed component line: ' + line)
isfill = lambda mac: mac.startswith('FILLER')
print('components %d (fillers %d)' % (len(comps), sum(1 for c in comps.values() if isfill(c[0]))))

def sites(name):
    mac, x, y, _ = comps[name]; x0, n = rows[y]; s = (x - x0) // SITE; return y, s, s + WID[mac]

occ = collections.defaultdict(set)      # row y -> occupied site indices by logic cells
for nm, (mac, x, y, _) in comps.items():
    if not isfill(mac):
        _, a, b = sites(nm); occ[y].update(range(a, b))

# ---------------- nets
ns = d.index('\nNETS'); ne = d.index('END NETS')
nets_hdr_end = d.index('\n', ns + 1)
blocks = re.split(r'\n    - ', d[nets_hdr_end:ne])
nets_pre = blocks[0]; netblk = collections.OrderedDict()
for b in blocks[1:]:
    m = re.match(r'(\S+)\s+((?:\(\s*\S+\s+\S+\s*\)\s*)*)(.*)', b, re.S)
    assert m, b[:80]
    netblk[m.group(1)] = [re.findall(r'\(\s*(\S+)\s+(\S+)\s*\)', m.group(2)), m.group(3)]
N_IN = len(netblk)
BUSY = [n for n in netblk if n.endswith('u_core.u_fs.busy')][0]
print('nets %d; busy net name in DEF: %r' % (N_IN, BUSY))

# ---- frozen wiring (every net that is NOT re-routed) and the pin pads of the cells to be placed
WH = {'metal1': 1700, 'metal2': 2000}      # wire widths
HALO = {'metal1': 1800, 'metal2': 2100}    # clearance kept between a new cell's pin pad and frozen wiring
RIP0 = {'_0523_', 'r2', '_1717_', '_1716_', '_1549_', BUSY}
def wire_rects(rest):
    out = []; body = rest.split('+ ROUTED', 1)
    if len(body) < 2: return out
    for st in re.split(r'\bNEW\b|\+ ROUTED', body[1]):
        st = st.strip().rstrip(';').strip(); mm = re.match(r'(metal[12])\s+(.*)', st)
        if not mm: continue
        lay, r_ = mm.groups(); hw = WH[lay] // 2; pts = []; via = None
        for t in re.finditer(r'\(\s*(-?\d+|\*)\s+(-?\d+|\*)(?:\s+(\d+))?\s*\)|(M2_M1\w*)', r_):
            if t.group(4): via = 1; continue
            x, y, e = t.groups()[:3]; px, py = (pts[-1][0], pts[-1][1]) if pts else (None, None)
            pts.append((px if x == '*' else int(x), py if y == '*' else int(y), e))
        if via:
            x, y, _ = pts[-1]
            for l2 in ('metal1', 'metal2'): out.append((l2, x - 1250, y - 1250, x + 1250, y + 1250))
            continue
        for i in range(len(pts) - 1):
            (x1, y1, e1), (x2, y2, e2) = pts[i], pts[i + 1]
            a = hw if e1 is None else int(e1); b2 = hw if e2 is None else int(e2)
            if y1 == y2: l, r = sorted((x1, x2)); out.append((lay, l - a, y1 - hw, r + b2, y1 + hw))
            else: l, r = sorted((y1, y2)); out.append((lay, x1 - hw, l - a, x1 + hw, r + b2))
    return out
GB = 20000; fgrid = collections.defaultdict(list)
for nm, (pp, rest) in netblk.items():
    if nm in RIP0: continue
    for r in wire_rects(rest):
        for gx in range(r[1] // GB, r[3] // GB + 1):
            for gy in range(r[2] // GB, r[4] // GB + 1): fgrid[(gx, gy)].append(r)
PADS = {}
for m in re.finditer(r'MACRO (\S+)(.*?)END \1\b', lef, re.S):
    if m.group(1) not in ('INVR03', 'MX2100'): continue
    L = []
    for p in re.finditer(r'PIN (\S+)(.*?)END \1\b', m.group(2), re.S):
        for lm in re.finditer(r'LAYER (metal[12]) ;(.*?)(?=LAYER|END)', p.group(2), re.S):
            for r in re.finditer(r'RECT ([\d.\-]+) ([\d.\-]+) ([\d.\-]+) ([\d.\-]+)', lm.group(2)):
                L.append((lm.group(1),) + tuple(round(float(v) * 1000) for v in r.groups()))
    PADS[m.group(1)] = L
def pads_clear(mac, x, y):
    for lay, a, b, c, e in PADS[mac]:
        px1, py1, px2, py2 = x + a - HALO[lay], y + b - HALO[lay], x + c + HALO[lay], y + e + HALO[lay]
        for gx in range(px1 // GB, px2 // GB + 1):
            for gy in range(py1 // GB, py2 // GB + 1):
                for r in fgrid.get((gx, gy), ()):
                    if r[0] == lay and r[1] < px2 and px1 < r[3] and r[2] < py2 and py1 < r[4]: return False
    return True

def ctr(name): mac, x, y, _ = comps[name]; return (x + WID[mac] * SITE / 2, y + 12675)

# ---------------- slot search
def find_slot(cx, cy, w, mac):
    best = None
    for y, (x0, n) in rows.items():
        dy = abs(y + 12675 - cy)
        if best and dy > best[0]: continue
        o = occ[y]
        s0 = int((cx - x0) // SITE)
        for k in range(0, 600):
            for s in ({s0 - k, s0 + k} if k else {s0}):
                if s < 2 or s + w + 2 > n: continue
                if any(t in o for t in range(s - 1, s + w + 1)): continue   # 1 free site margin each side
                if not pads_clear(mac, rows[y][0] + s * SITE, y): continue   # no frozen wire may touch / come close to the new cell's pin pads
                dist = dy + abs(x0 + s * SITE + w * SITE / 2 - cx)
                if best is None or dist < best[0]: best = (dist, y, s)
            if best and k * SITE > best[0]: break
    if not best: sys.exit('STOP: no free slot of %d sites near (%d,%d)' % (w, cx, cy))
    _, y, s = best
    occ[y].update(range(s, s + w)); return rows[y][0] + s * SITE, y

newc = collections.OrderedDict(); delc = []; touched = collections.defaultdict(set)

# ---------------- 1. reset: _0523_ split into 4 clusters
drv = '_3328_'; assert comps[drv][0] == 'INVR00' and ('_3328_', 'OUT1') in netblk['_0523_'][0]
loads = [(c, p) for c, p in netblk['_0523_'][0] if c != drv]
K = 4
pts = [ctr(c) for c, p in loads]
ix = sorted(range(len(pts)), key=lambda i: (pts[i][0] // 1200, pts[i][1]))
cent = [pts[ix[int((j + 0.5) * len(ix) / K)]] for j in range(K)]
for it in range(60):
    grp = [[] for _ in range(K)]
    for i, p in enumerate(pts):
        grp[min(range(K), key=lambda j: (p[0] - cent[j][0]) ** 2 + (p[1] - cent[j][1]) ** 2)].append(i)
    new = [(sum(pts[i][0] for i in g) / len(g), sum(pts[i][1] for i in g) / len(g)) if g else cent[j] for j, g in enumerate(grp)]
    if new == cent: break
    cent = new
print('reset clusters: sizes', [len(g) for g in grp])
y, a, b = sites(drv); occ[y].difference_update(range(a, b)); touched[y].update(range(a - 1, b + 1)); delc.append(drv)
rst_nets = ['_0523_'] + ['eco_rst_n%d' % j for j in range(1, K)]
new_netpins = {}
for j in range(K):
    nm = 'eco_rst_%d' % j
    x, yy = find_slot(cent[j][0], cent[j][1], WID['INVR03'], 'INVR03')
    newc[nm] = ['INVR03', x, yy, '    - %s INVR03 + PLACED ( %d %d ) N ;' % (nm, x, yy)]
    a = (x - rows[yy][0]) // SITE
    touched[yy].update(range(a - 1, a + WID['INVR03'] + 1))
    new_netpins[rst_nets[j]] = [loads[i] for i in grp[j]] + [(nm, 'OUT1')]
    print('  %s at (%.1f, %.1f) um drives %d loads (cluster centre %.0f, %.0f)' % (nm, x / 1000, yy / 1000, len(grp[j]), cent[j][0] / 1000, cent[j][1] / 1000))
netblk['r2'][0] = [(c, p) for c, p in netblk['r2'][0] if c != drv] + [('eco_rst_%d' % j, 'IN1') for j in range(K)]
netblk['_0523_'][0] = new_netpins['_0523_']
for j in range(1, K): netblk[rst_nets[j]] = [new_netpins[rst_nets[j]], '+ USE SIGNAL ;']
load_net = {}        # (inst, pin) -> (new net, old net), for the verilog edit
for j in range(1, K):
    for c, p in new_netpins[rst_nets[j]]:
        if not c.startswith('eco_rst'): load_net[(c, p)] = (rst_nets[j], '_0523_')

# ---------------- 2. mux copy for _1717_
mx = '_4872_'; assert comps[mx][0] == 'MX2100' and (mx, 'OUT1') in netblk['_1717_'][0]
ml = [(c, p) for c, p in netblk['_1717_'][0] if c != mx]
ml.sort(key=lambda cp: ctr(cp[0])[0])
half = len(ml) // 2
B = ml[:half]; A = ml[half:]
bx = sum(ctr(c)[0] for c, p in B) / len(B); by = sum(ctr(c)[1] for c, p in B) / len(B)
mxn = 'eco_mx_0'
x, yy = find_slot(bx, by, WID['MX2100'], 'MX2100')
newc[mxn] = ['MX2100', x, yy, '    - %s MX2100 + PLACED ( %d %d ) N ;' % (mxn, x, yy)]
a = (x - rows[yy][0]) // SITE; touched[yy].update(range(a - 1, a + WID['MX2100'] + 1))
print('mux copy %s at (%.1f, %.1f) um drives %d loads; _4872_ keeps %d' % (mxn, x / 1000, yy / 1000, len(B), len(A)))
netblk['_1717_'][0] = A + [(mx, 'OUT1')]
netblk['eco_mx_out'] = [B + [(mxn, 'OUT1')], '+ USE SIGNAL ;']
for c, p in B: load_net[(c, p)] = ('eco_mx_out', '_1717_')
for net, pin in (('_1716_', 'D0'), ('_1549_', 'D1'), (BUSY, 'S')):
    netblk[net][0] = netblk[net][0] + [(mxn, pin)]

# ---------------- 3. fillers: remove those on touched/new sites, re-tile the gaps
for nm in delc: del comps[nm]
for nm, c in newc.items(): comps[nm] = c
fill_removed = 0
for nm in [n for n, c in comps.items() if isfill(c[0])]:
    mac, x, y, _ = comps[nm]
    if y not in touched: continue
    a = (x - rows[y][0]) // SITE; b = a + WID[mac]
    if any(t in occ[y] or t in touched[y] for t in range(a, b)): del comps[nm]; fill_removed += 1
FW = sorted([(WID[k], k) for k in WID if k.startswith('FILLER')], reverse=True)
covered = collections.defaultdict(set)
for nm, (mac, x, y, _) in comps.items():
    if y in touched:
        a = (x - rows[y][0]) // SITE; covered[y].update(range(a, a + WID[mac]))
nfill = 0
for y in touched:
    x0, n = rows[y]; s = 0
    while s < n:
        if s in covered[y]: s += 1; continue
        e = s
        while e < n and e not in covered[y]: e += 1
        while s < e:
            w, k = next((w, k) for w, k in FW if w <= e - s)
            nfill += 1; nm = 'FILLER_ECO_%d' % nfill; X = x0 + s * SITE
            comps[nm] = [k, X, y, '    - %s %s + SOURCE DIST + PLACED ( %d %d ) N ;' % (nm, k, X, y)]; s += w
print('fillers removed %d, added %d' % (fill_removed, nfill))

# ---------------- sanity: no overlaps, every site of a touched row covered exactly once
for y in touched:
    x0, n = rows[y]; cnt = collections.Counter()
    for nm, (mac, x, yy, _) in comps.items():
        if yy == y:
            a = (x - x0) // SITE; cnt.update(range(a, a + WID[mac]))
    bad = [s for s in range(n) if cnt[s] != 1]
    if bad: sys.exit('STOP: row %d has sites covered != 1: %s' % (y, bad[:10]))
print('row check OK for %d touched rows' % len(touched))

# ---------------- write DEF
ctext = '\n'.join(c[3] for c in comps.values())
ntext = nets_pre
for nm, (pins, rest) in netblk.items():
    ntext += '\n    - %s %s\n      %s' % (nm, ' '.join('( %s %s )' % cp for cp in pins), rest.lstrip())
newdef = d[:cs] + '\nCOMPONENTS %d ;\n' % len(comps) + ctext + '\n' + d[ce:ns] + '\nNETS %d ;' % len(netblk) + ntext + '\n' + d[ne:]
open(os.path.join(out, 'directflash_rt_perf_in.def'), 'w').write(newdef)
print('wrote DEF: components %d, nets %d (was %d)' % (len(comps), len(netblk), N_IN))

# ---------------- verilog netlists
def edit_v(src, dst):
    v = open(src).read()
    def inst_span(name):
        m = re.search(r'\n[ \t]*(\w+)[ \t]+' + re.escape(name) + r'[ \t]*\(', v)
        if not m: return None
        return m.start() + 1, v.index(');', m.end()) + 2
    t_inv = v[slice(*inst_span('_3328_'))]; t_mx = v[slice(*inst_span('_4872_'))]
    for (c, p), (nn, old) in load_net.items():
        sp = inst_span(c); assert sp, c
        txt = v[sp[0]:sp[1]]
        pat = r'\.%s\(\s*%s\s*\)' % (re.escape(p), re.escape(old))
        assert re.search(pat, txt), (c, p, old, txt)
        v = v[:sp[0]] + re.sub(pat, '.%s(%s)' % (p, nn), txt, count=1) + v[sp[1]:]
    sp = inst_span('_3328_'); v = v[:sp[0]] + v[sp[1]:].lstrip('\n')
    def mk(t, mac, name, mp):
        t = re.sub(r'^(\s*)(\w+)(\s+)\S+', lambda m: m.group(1) + mac + m.group(3) + name, t, count=1)
        for p, net in mp.items():
            t, k = re.subn(r'\.%s\(\s*[^)]*?\s*\)' % re.escape(p), lambda m: '.%s(%s)' % (p, net), t, count=1); assert k == 1, (p, t)
        return t
    adds = ''
    for j in range(K): adds += mk(t_inv, 'INVR03', 'eco_rst_%d' % j, {'OUT1': rst_nets[j], 'IN1': 'r2'}) + '\n'
    adds += mk(t_mx, 'MX2100', mxn, {'S': '\\' + BUSY + ' ', 'D0': '_1716_', 'D1': '_1549_', 'OUT1': 'eco_mx_out'}) + '\n'
    k = v.index(' assign ') if ' assign ' in v else v.rindex('endmodule')
    v = v[:k] + adds + v[k:]
    decl = ''.join(' wire %s;\n' % n for n in rst_nets[1:] + ['eco_mx_out'])
    k = v.index('\n wire ') + 1
    v = v[:k] + decl + v[k:]
    open(dst, 'w').write(v)
for f in ('directflash_rt_sim.v', 'directflash_rt_pwr.v'):
    if os.path.exists(os.path.join(rdir, f)):
        edit_v(os.path.join(rdir, f), os.path.join(out, f)); print('wrote', f)
    else: print('note: %s not found in %s (skipped)' % (f, rdir))

# ---------------- fake report naming the nets to re-route (for tools/eco_gen.py)
ripn = rst_nets + ['r2', '_1717_', 'eco_mx_out', '_1716_', '_1549_', BUSY]
open(os.path.join(out, 'eco_perf_drc.rpt'), 'w').write(
    'violation type: Short\n  srcs: ' + ' '.join('net:' + n for n in ripn) + '\n  bbox = ( 1.0, 1.0 ) - ( 1.1, 1.1 ) on Layer metal1\n')
print('nets to re-route (%d): %s' % (len(ripn), ' '.join(ripn)))
