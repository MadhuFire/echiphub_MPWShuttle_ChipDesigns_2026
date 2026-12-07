#!/usr/bin/env python3
"""Chip assembly for DirectFlash01 (OS0270, 5x5 mm frame): frame + core + pad bridges + power straps + ID block -> OS0270.gds / OS0270.cdl

Run (KLayout batch, identical in the VM and in a sandbox; the geometry comes from chip/geometry.json = the same file that produced the pins and the router keep-outs):
  klayout -b -r tools/assemble_chip.py -rd frame=frame5mmx5mm.gds -rd frame_cdl=frame5mmx5mm.cdl -rd iolib_cdl=core_iolib_cp8d.cdl \
      -rd core=directflash_core.gds -rd core_cdl=directflash_core.cdl -rd core_def=directflash_rt.def -rd idblk=OS0270_SN.gds \
      -rd out=OS0270.gds -rd out_cdl=OS0270.cdl

What it does
  1. top cell OS0270: frame5mmx5mm at (0,0), directflash_core at the die origin (orgx, orgy), the unmodified ID block at id_block.x/y
  2. every signal pin of the core (from the DEF) is bridged to the port bar of the pad it overlaps:
       bottom/top pins (metal2): a vertical metal2 bridge;  left/right pins (metal1): via + horizontal metal2 bridge
  3. GROUND straps (metal2, 20 um) between the frame ground ring and the core GROUND ring, bottom side, with via arrays (2 straps);
     VDD: mode 'fingers' (default of this pack) = no core VDD ring, metal1 fingers from the frame VDD ring to every VDD rail end (tools/vdd_fingers.py);
     mode 'ring' = the old way (core VDD ring + 2 VDD straps)
  4. pad / supply labels copied to the top cell (needed for the chip-level LVS)
  5. OS0270.cdl: self-contained top netlist (cell library + core + frame + top)
Everything added inside the die is asserted to lie inside the router keep-out zones, and the core power-ring rails are asserted to be where
geometry.json expects them; any mismatch stops the script with a message (nothing is written)."""
import re, os, sys, json
try:
    import pya
except ImportError:
    import klayout.db as pya
G = globals()
def P(name, default=None): return G.get(name, default)
HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in G else 'tools'
sys.path.insert(0, HERE)
import padlib

GEOM = json.load(open(P('geom', os.path.join(HERE, '..', 'chip', 'geometry.json'))))
FRAME = P('frame'); CORE = P('core'); DEFF = P('core_def'); IDB = P('idblk')
OUT = P('out', GEOM['top'] + '.gds'); OUT_CDL = P('out_cdl', GEOM['top'] + '.cdl')
FRAME_CDL = P('frame_cdl'); IOLIB_CDL = P('iolib_cdl'); CORE_CDL = P('core_cdl')
TOP = GEOM['top']; FRAME_TOP = GEOM['frame_top']; CORE_TOP = GEOM['core_top']; ID_TOP = GEOM['id_top']
ORGX = GEOM['orgx']; ORGY = GEOM['orgy']; DX = GEOM['die_x']; DY = GEOM['die_y']
ID_X = GEOM['id_block']['x']; ID_Y = GEOM['id_block']['y']; ID_W = GEOM['id_block']['w']; ID_H = GEOM['id_block']['h']
NPINS = len(GEOM['signals'])
for need in ('FRAME', 'CORE', 'DEFF', 'IDB', 'FRAME_CDL', 'IOLIB_CDL', 'CORE_CDL'):
    if not G[need]:
        raise SystemExit('missing parameter: ' + need.lower() + '  (see the usage text at the top of this file)')

def norm(n):
    """pin / net name as used for matching between DEF, CDL and geometry.json: no escapes, upper case"""
    return n.replace('\\', '').upper()

# ---------------------------------------------------------------- load the three layouts into one
def cellnames(p):
    t = pya.Layout(); t.read(p); return {c.name for c in t.each_cell()}
n1, n2, n3 = cellnames(FRAME), cellnames(CORE), cellnames(IDB)
dup = (n1 & n2) | (n1 & n3) | (n2 & n3)
if dup:
    raise SystemExit('cell name clash between frame / core / ID block: %s' % sorted(dup))
if ID_TOP not in n3 or TOP in n3:
    raise SystemExit('ID block file must contain the cell %s (and not a cell named %s): rename its top cell, nothing else' % (ID_TOP, TOP))
L = pya.Layout()
for p in (FRAME, CORE, IDB):
    L.read(p)
dbu = L.dbu
assert abs(dbu - 0.001) < 1e-9, 'expected 0.001 um database unit'
def U(v): return int(round(v / dbu))
def BOX(x1, y1, x2, y2): return pya.Box(U(x1), U(y1), U(x2), U(y2))
M1 = L.layer(8, 0); M2 = L.layer(10, 0); VIA = L.layer(9, 0)
frame = L.cell(FRAME_TOP); core = L.cell(CORE_TOP); idc = L.cell(ID_TOP)
top = L.create_cell(TOP)
top.insert(pya.CellInstArray(frame.cell_index(), pya.Trans(0, 0)))
top.insert(pya.CellInstArray(core.cell_index(), pya.Trans(U(ORGX), U(ORGY))))
top.insert(pya.CellInstArray(idc.cell_index(), pya.Trans(U(ID_X), U(ID_Y))))
assert abs(frame.bbox().right * dbu - GEOM['frame_size']) < 1e-6, 'frame is not the expected frame size'
assert idc.bbox() == pya.Box(0, 0, U(ID_W), U(ID_H)), 'ID block is not %g x %g um with its origin at (0,0)' % (ID_W, ID_H)
cb = core.bbox()
SLACK = 13 if GEOM.get('vdd_mode') == 'fingers' else 2          # fingers mode: the VDD strips (inside the frame VDD band) belong to the core cell
assert cb.left >= -U(SLACK) and cb.bottom >= -U(2) and cb.right <= U(DX) + U(SLACK) and cb.top <= U(DY) + U(2), 'core GDS is larger than the die %g x %g um: bbox %s' % (DX, DY, cb)   # pin squares stick out 1.2 um

# ---------------------------------------------------------------- frame pads (numbering = same as the PAD labels / tools/verify_pins_vs_frame.py)
pads = padlib.pad_table(L, frame)
assert len(pads) == 44, 'expected 44 signal pads, found %d' % len(pads)

# ---------------------------------------------------------------- core pins and power-ring rails from the DEF
d = open(DEFF).read()
sec = d.split('\nPINS', 1)[1].split('END PINS')[0]
pins = {}
for st in sec.split(';'):
    m = re.search(r'-\s+(\S+)\s', st)
    if not m: continue
    lay = re.search(r'\+\s+LAYER\s+(\w+)', st); fx = re.search(r'(?:FIXED|PLACED)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)', st)
    if not (lay and fx) or re.search(r'USE\s+(POWER|GROUND)', st): continue
    pins[norm(m.group(1))] = (lay.group(1), int(fx.group(1)) / 1000.0, int(fx.group(2)) / 1000.0)
want = {norm(v) for v in GEOM['signals'].values()}
assert set(pins) == want, 'DEF pins differ from geometry.json: missing %s, extra %s' % (sorted(want - set(pins)), sorted(set(pins) - want))

# net aliases: an output pin can be an alias of an internal net ("- da.d16 ( PIN a_div16 ) ..."); the CDL body only uses the internal name
alias = {}
nets_sec = d.split('\nNETS', 1)[1].split('END NETS')[0]
for m in re.finditer(r'-\s+(\S+)((?:\s+\([^)]*\))+)', nets_sec):
    for pn in re.findall(r'\(\s*PIN\s+(\S+)\s*\)', m.group(2)):
        if norm(pn) != norm(m.group(1)): alias[norm(m.group(1))] = norm(pn)
print('net aliases (internal net -> pin): %d' % len(alias), {k: alias[k] for k in sorted(alias)[:8]}, '...' if len(alias) > 8 else '')

rails = {}
sn = d.split('SPECIALNETS', 1)[1].split('END SPECIALNETS')[0]
for net in re.split(r'\n\s*-\s+', sn)[1:]:
    name = net.split()[0]
    for lay, w, x1, y1, x2, y2 in re.findall(r'(metal\d)\s+(\d+)\s+\+\s+SHAPE\s+\w+\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(\*|-?\d+)\s+(\*|-?\d+)\s*\)', net):
        w = int(w) / 1000.0
        if w < 29: continue
        x1 = int(x1) / 1000.0; y1 = int(y1) / 1000.0
        x2 = x1 if x2 == '*' else int(x2) / 1000.0; y2 = y1 if y2 == '*' else int(y2) / 1000.0
        rails.setdefault(name, []).append((lay, w, x1 + ORGX, y1 + ORGY, x2 + ORGX, y2 + ORGY))
def bottom_m1_rail(net):
    c = [r for r in rails[net] if r[0] == 'metal1' and abs(r[3] - r[5]) < 1e-6]
    r = min(c, key=lambda r: r[3]); return r[3], r[1], min(r[2], r[4]), max(r[2], r[4])   # centre y (chip), width, x1, x2
vdd_yc, vdd_w, vdd_x1, vdd_x2 = bottom_m1_rail('VDD')
gnd_yc, gnd_w, gnd_x1, gnd_x2 = bottom_m1_rail('GROUND')
assert vdd_yc < gnd_yc, 'expected VDD to be the outer (lower) ring on the bottom side'
RC = GEOM['core_rails_bottom_chip_y']
assert abs(vdd_yc - RC['vdd_centre']) < 0.5 and abs(gnd_yc - RC['gnd_centre']) < 0.5 and abs(vdd_w - RC['width']) < 0.5 and abs(gnd_w - RC['width']) < 0.5, \
    'core power rails are not where geometry.json expects them (VDD %.2f GROUND %.2f width %.1f): the router keep-out zones would not match the straps' % (vdd_yc, gnd_yc, vdd_w)
for xs in GEOM['gnd_straps_x'] + GEOM['vdd_straps_x']:
    assert min(gnd_x1, vdd_x1) <= xs[0] and xs[1] <= max(gnd_x2, vdd_x2), 'strap x %s is outside the core rail' % xs
    for i in frame.each_inst():                          # the strap must run in a gap between pad cells
        b = i.bbox()
        assert not (b.bottom <= 0 and b.right * dbu > xs[0] - 3 and b.left * dbu < xs[1] + 3), 'strap x %s crosses the bottom pad cell %s' % (xs, i.cell.name)

# ---------------------------------------------------------------- 1) pad bridges
r_m1 = pya.Region(); r_m2 = pya.Region(); r_via = pya.Region()
core_to_net = {}
for name, (lay, fx, fy) in sorted(pins.items()):
    px = ORGX + fx; py = ORGY + fy
    sd = ('bottom' if abs(fy) < 1e-6 else 'top' if abs(fy - DY) < 1e-6 else 'left' if abs(fx) < 1e-6 else 'right' if abs(fx - DX) < 1e-6 else None)
    assert sd, 'pin %s is not on the die edge' % name
    along = px if sd in ('bottom', 'top') else py
    hit = []
    for k, p in pads.items():
        if p['side'] != sd: continue
        bb = p['bar']
        lo, hi = (bb.left, bb.right) if sd in ('bottom', 'top') else (bb.bottom, bb.top)
        if min(hi * dbu, along + 1.2) - max(lo * dbu, along - 1.2) > 0.5: hit.append(k)
    assert len(hit) == 1, 'pin %s matches pads %s' % (name, hit)
    k = hit[0]; p = pads[k]; bb = p['bar']
    assert norm(GEOM['signals'][str(k)]) == name, 'pin %s sits on PAD%d but geometry.json assigns PAD%d to %s' % (name, k, k, GEOM['signals'][str(k)])
    core_to_net[name] = 'PAD%d' % k if p['cell'] == 'ASPAD00' else 'PAD%d_OUT' % k
    lo_s = (bb.left if sd in ('bottom', 'top') else bb.bottom) * dbu; hi_s = (bb.right if sd in ('bottom', 'top') else bb.top) * dbu
    narrow = (hi_s - lo_s) < 5.0      # SPAD00 bar is 2.5 um wide: add a rectangular landing block over its end (avoids a diagonal neck)
    if sd in ('bottom', 'top'):
        assert lay == 'metal2'
        yin = bb.top * dbu if sd == 'bottom' else bb.bottom * dbu           # inner end of the bar
        if narrow: r_m2.insert(BOX(min(lo_s, px - 1.2), yin - 1.4, max(hi_s, px + 1.2), yin + 1.4))
        if sd == 'bottom': r_m2.insert(BOX(px - 1.2, yin - (0 if narrow else 1.4), px + 1.2, py + 1.2))
        else:              r_m2.insert(BOX(px - 1.2, py - 1.2, px + 1.2, yin + (0 if narrow else 1.4)))
    else:
        assert lay == 'metal1'
        # The via is NOT put on the pin: a router metal2 wire may run vertically just inside the die edge (it did on OS0270: x = pin + 1.95 um) and a metal2
        # pad on the pin would touch it (chip LVS: two pad nets shorted). The via sits OFF um OUTSIDE the die, joined to the pin by a metal1 stub (outside = no core wiring there).
        OFF = 4.9; vx = px - OFF if sd == 'left' else px + OFF
        r_via.insert(BOX(vx - 0.75, py - 0.75, vx + 0.75, py + 0.75)); r_m1.insert(BOX(min(px, vx) - 1.25, py - 1.25, max(px, vx) + 1.25, py + 1.25))
        xin = bb.right * dbu if sd == 'left' else bb.left * dbu
        if narrow: r_m2.insert(BOX(xin - 1.4, min(lo_s, py - 1.25), xin + 1.4, max(hi_s, py + 1.25)))
        if sd == 'left': r_m2.insert(BOX(xin - (0 if narrow else 1.4), py - 1.25, vx + 1.25, py + 1.25))
        else:            r_m2.insert(BOX(vx - 1.25, py - 1.25, xin + (0 if narrow else 1.4), py + 1.25))
    print('pin %-12s %-6s (%.2f,%.2f) -> PAD%d %s  (%s)' % (name, sd, px, py, k, p['cell'], core_to_net[name]))

# ---------------------------------------------------------------- 1b) VDD without a core ring: fingers from the frame VDD ring to the VDD rail ends (mode 'vdd_mode' in geometry.json)
VDD_MODE = GEOM.get('vdd_mode', 'ring')
assert VDD_MODE in ('ring', 'fingers'), "vdd_mode must be 'ring' or 'fingers'"
if VDD_MODE == 'fingers':
    import vdd_fingers
    FINGERS, rep = vdd_fingers.apply(L, core, top, frame, d, GEOM, r_m1, [(fx, fy) for (_, fx, fy) in pins.values()], (M1, M2),
                                     zones_m1=(None if P('allow_unprotected') else True))
    print(rep)                                   # fingers + strips are inside the core cell now
# ---------------------------------------------------------------- 2) power straps (bottom side)
r_str = pya.Region()                                     # everything the straps add (for the keep-out assertion)
def cut_grid(x1, x2, y1, y2, edge=2.0, pitch=3.5):
    cs = []; x = x1 + edge + 0.75
    while x + 0.75 <= x2 - edge + 1e-9:
        y = y1 + edge + 0.75
        while y + 0.75 <= y2 - edge + 1e-9:
            cs.append(BOX(x - 0.75, y - 0.75, x + 0.75, y + 0.75)); y += pitch
        x += pitch
    return cs
def strap(xs, y_lo_vias, y_bot, y_rail_c, w_rail):
    x1, x2 = xs
    y_top = y_rail_c + w_rail / 2 - 7.0          # keep-out zones (chip/geometry.json -> keepout_alloc.tcl) extend beyond this
    r_m2.insert(BOX(x1, y_bot, x2, y_top)); r_str.insert(BOX(x1, y_bot, x2, y_top))
    for b in cut_grid(x1, x2, y_lo_vias[0], y_lo_vias[1]): r_via.insert(b)
    for b in cut_grid(x1, x2, y_rail_c - w_rail / 2 + 1.0, y_top, edge=1.0): r_via.insert(b); r_str.insert(b)
    return y_top
# GROUND: frame ground ring (metal1 band chip y 0..48.7) -> core inner ring ; the strap passes over the VDD rail (metal2 over metal1, no via there)
for xs in GEOM['gnd_straps_x']: gnd_top = strap(xs, (1.0, 47.7), 1.0, gnd_yc, gnd_w)
# VDD: frame VDD ring (metal1 band chip y 214.2..304.9) -> core outer ring
vdd_top = float('nan')
if VDD_MODE == 'ring':
    for xs in GEOM['vdd_straps_x']: vdd_top = strap(xs, (215.2, 303.9), 215.2, vdd_yc, vdd_w)
print('core rails (chip): VDD bottom rail centre y=%.2f, GROUND bottom rail centre y=%.2f (%.0f um wide); strap tops %.1f / %.1f; %d GROUND + %d VDD straps' %
      (vdd_yc, gnd_yc, vdd_w, vdd_top, gnd_top, len(GEOM['gnd_straps_x']), len(GEOM['vdd_straps_x']) if VDD_MODE == 'ring' else 0))

# everything added inside the die (straps, ID block) must lie in the router keep-out zones
die_box = pya.Region(BOX(ORGX, ORGY, ORGX + DX, ORGY + DY))
zr = pya.Region()
for nm, z in padlib.keepout_zones(GEOM): zr.insert(BOX(z[0] + ORGX, z[1] + ORGY, z[2] + ORGX, z[3] + ORGY))
r_str.insert(BOX(ID_X, ID_Y, ID_X + ID_W, ID_Y + ID_H))
outside = (r_str & die_box) - zr
assert outside.is_empty(), 'strap / ID block metal lies outside the router keep-out zones: %s' % outside.bbox()

for lay, reg in ((M1, r_m1), (M2, r_m2), (VIA, r_via)):
    top.shapes(lay).insert(reg.merged() if lay != VIA else reg)

# ---------------------------------------------------------------- 3) labels for the chip-level LVS
n_lab = 0
for li in L.layer_indexes():
    for s in frame.shapes(li).each():
        if s.is_text() and re.fullmatch(r'PAD\d+|VDD|GROUND', s.text_string):
            top.shapes(li).insert(s.text); n_lab += 1
print('labels copied:', n_lab)

L.write(OUT)
print('wrote', OUT, '| top cells:', [c.name for c in L.top_cells()])

# ---------------------------------------------------------------- 4) top-level netlist (self-contained)
def blocks(txt, name):
    m = re.search(r'^\.subckt\s+%s\b.*?^\.ends[^\n]*\n' % re.escape(name), txt, re.S | re.I | re.M)
    assert m, 'subckt %s not found' % name
    return m.group(0)
io = open(IOLIB_CDL).read(); fc = open(FRAME_CDL).read(); cc = open(CORE_CDL).read()
fsub = blocks(fc, FRAME_TOP); csub = blocks(cc, CORE_TOP.upper() if re.search(r'^\.subckt\s+%s\b' % CORE_TOP.upper(), cc, re.I | re.M) else CORE_TOP)
fports = fsub.split('\n')[0].split()[2:]
cports = csub.split('\n')[0].split()[2:]
ext = [p for p in fports if not p.endswith('_OUT') and p.startswith('PAD')]
def canon(tok):
    """CDL token -> canonical pin/net name: 'LHS|RHS' alias tokens (verilog2spice) resolve to whichever part is a core pin"""
    t = tok.lstrip('\\')
    if '|' in t:
        for part in t.split('|'):
            if norm(part) in pins: return norm(part)
        return norm(t.split('|')[0])
    return alias.get(norm(t), tok)
uports = []
for p in cports:
    c = canon(p)
    if c not in uports: uports.append(c)       # the core netlist lists GROUND/VDD twice; a child circuit needs one pin per net
missing = [p for p in uports if p not in pins and p not in ('VDD', 'GROUND')]
assert not missing, 'core CDL ports that are neither a DEF pin nor VDD/GROUND: %s' % missing[:10]
assert {p for p in uports if p in pins} == set(pins), 'core CDL does not list all %d DEF pins' % len(pins)
cmap = [p if p in ('VDD', 'GROUND') else core_to_net[p] for p in uports]
body = []
for ln in csub.split('\n')[1:]:
    if ln.strip() and not ln.lstrip().startswith(('*', '.')):
        toks = ln.split()
        ln = ' '.join(canon(t) if i_ > 0 else t for i_, t in enumerate(toks))   # first token = instance name
    body.append(ln)
csub = '.SUBCKT %s %s\n' % (csub.split('\n')[0].split()[1], ' '.join(uports)) + '\n'.join(body)
with open(OUT_CDL, 'w') as f:
    f.write('* %s: chip-level netlist (self-contained). Generated by tools/assemble_chip.py\n*\n' % TOP)
    f.write(io.rstrip('\n') + '\n\n')
    f.write(csub.rstrip('\n') + '\n\n' + fsub.rstrip('\n') + '\n\n')
    f.write('.SUBCKT %s %s VDD GROUND\n' % (TOP, ' '.join(ext)))
    f.write('XFRAME %s %s\n' % (' '.join(fports), FRAME_TOP))
    f.write('XCORE %s %s\n' % (' '.join(cmap), CORE_TOP.upper()))
    f.write('.ENDS %s\n' % TOP)
print('wrote', OUT_CDL, '| core pin -> net:', {k: v for k, v in sorted(core_to_net.items())})
