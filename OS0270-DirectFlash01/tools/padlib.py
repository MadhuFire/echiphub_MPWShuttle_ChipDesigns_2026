"""Shared pad-frame helpers (used by gen_pins.py, verify_pins_vs_frame.py and assemble_chip.py).
Pad numbering = the numbering of the frame's PAD labels / CDL: bottom left->right, right bottom->top, top right->left, left top->bottom,
supply pads (PVDD01/PVSS01) are not numbered.  The port bar of a pad is its inner-edge metal2 bar (pad-local y 0..10 um)."""
try:
    import klayout.db as pya
except ImportError:
    import pya

def load(path):
    L = pya.Layout(); L.read(path)
    tops = [c for c in L.top_cells()]
    assert len(tops) == 1, 'frame must have one top cell'
    return L, tops[0]

def pad_table(L, frame):
    """-> {n: dict(inst, side, cell, bar=Box in dbu (chip coordinates))}"""
    M2 = L.layer(10, 0)
    bars = {}
    for nm in ('SPAD00', 'ASPAD00'):
        c = L.cell(nm)
        bars[nm] = (pya.Region(c.begin_shapes_rec(M2)) & pya.Region(pya.Box(-5000, 0, 210000, 10000))).merged()
    fb = frame.bbox()
    def side_of(i):
        b = i.bbox()
        if b.bottom <= fb.bottom: return 'bottom'
        if b.top >= fb.top: return 'top'
        if b.left <= fb.left: return 'left'
        return 'right'
    sig = [i for i in frame.each_inst() if i.cell.name.endswith('PAD00') and not i.cell.name.startswith('PV')]
    order = {'bottom': lambda i: i.bbox().left, 'right': lambda i: i.bbox().bottom,
             'top': lambda i: -i.bbox().left, 'left': lambda i: -i.bbox().bottom}
    pads = {}; n = 1
    for s in ('bottom', 'right', 'top', 'left'):
        for i in sorted([k for k in sig if side_of(k) == s], key=order[s]):
            pads[n] = dict(inst=i, side=s, cell=i.cell.name, bar=bars[i.cell.name].transformed(i.trans).bbox())
            n += 1
    return pads

def snap(v, pitch, off):
    return round(off + round((v - off) / pitch) * pitch, 4)

def keepout_zones(G):
    """Router keep-out zones in DIE coordinates: [(name, [x1, y1, x2, y2]), ...]  (single implementation: gen_pins.py writes them to the
    router script, assemble_chip.py asserts that everything it adds inside the die lies inside these zones)."""
    ORGX, ORGY = G['orgx'], G['orgy']; idb = G['id_block']; rc = G['core_rails_bottom_chip_y']
    zones = []
    idz = [idb['x'] - ORGX - 10, idb['y'] - ORGY - 15, idb['x'] - ORGX + idb['w'] + 10, idb['y'] - ORGY + idb['h'] + 5]
    if idz[2] > 0 and idz[3] > 0 and idz[0] < G['die_x'] and idz[1] < G['die_y']:        # the ID block is inside the die: keep the router away from it
        zones.append(('Silicon-Number ID block', idz))                                    # (in the pad-ring corner outside the die: no zone needed)
    for nm, xs, rail, extra in (('GROUND strap', G['gnd_straps_x'], rc['gnd_centre'], 4.0), ('VDD strap', G['vdd_straps_x'], rc['vdd_centre'], 2.0)):
        top = rail + rc['width'] / 2 - 7.0 - ORGY + extra                       # strap top (die y) + margin
        for x1, x2 in xs:
            zones.append((nm, [x1 - ORGX - 5, 0.0, x2 - ORGX + 5, top]))
    return zones

# ---------------------------------------------------------------- VDD fingers (no core VDD ring: the VDD rail ends are joined to the frame VDD ring by metal1 fingers)
ROW_H = 25.35; RING_VDD_OFF = 93.0          # row height; VDD ring outer edge = core edge - 93 (core_offsets 30 + 2 x width 30 + spacing 3)
FINGER = dict(halfw=3.5, zhalf=3.8, skip=5.5, overlap=6.0)   # rail half width; router keep-out half height; no finger/keep-out within 'skip' of a left/right pin; overlap into the rail end

def finger_rows(G, pins):
    """-> [(side, y_die)] one finger per VDD rail end.  pins = [(x, y), ...] die coordinates of the signal pins (left/right ones block the rows next to them).
    VDD rails (followpin) sit on the TOP edge of every kept row: y = core bottom + 25.35 + 50.7 k (every second row is deleted by floorplan_cp8d.tcl)."""
    llx, lly, urx, ury = G['core_area_die']; DX = G['die_x']
    ys = []; k = 0
    while lly + ROW_H + 2 * ROW_H * k <= ury + 0.01:
        ys.append(round(lly + ROW_H + 2 * ROW_H * k, 3)); k += 1
    rows = []
    for side, edge in (('left', 0.0), ('right', DX)):
        for y in ys:
            if any(abs(px - edge) < 1e-6 and abs(py - y) < FINGER['skip'] for px, py in pins): continue
            rows.append((side, y))
    return rows

def finger_zones(G, pins):
    """router keep-out zones, METAL1 ONLY (die coordinates): [(side, y, [x1,y1,x2,y2])]"""
    llx, lly, urx, ury = G['core_area_die']; DX = G['die_x']; out = []
    for side, y in finger_rows(G, pins):
        if side == 'left': x1, x2 = 0.0, llx - RING_VDD_OFF + FINGER['overlap']
        else:              x1, x2 = urx + RING_VDD_OFF - FINGER['overlap'], DX
        out.append((side, y, [x1, y - FINGER['zhalf'], x2, y + FINGER['zhalf']]))
    return out
