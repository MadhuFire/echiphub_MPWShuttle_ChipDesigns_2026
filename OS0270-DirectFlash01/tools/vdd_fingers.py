"""No core VDD ring: remove the VDD ring from the core GDS and join every VDD rail end to the FRAME VDD ring with a metal1 finger.
The fingers and two metal1 strips (lying INSIDE the frame VDD band, one per side, joining the fingers) are put into the CORE cell: the hierarchical LVS extracts
the core on its own and needs all VDD rails to be one net inside it (a ring did that before).
Used by assemble_chip.py (mode 'vdd_mode': 'fingers' in chip/geometry.json).  Pure KLayout, no OpenROAD.
  - the ring = the 30 um wide VDD SPECIALNET shapes of the routed DEF (metal2 verticals, metal1 horizontals); its metal and the via cells inside it are deleted from the core cell
  - the rails = the 7 um wide VDD followpin shapes of the DEF; each end gets a finger (metal1, 7 um) from the rail end (6 um overlap) to the frame VDD band (1 um overlap)
  - a finger is only drawn if nothing else (metal1) lies within 1.5 um of it; every rail must keep at least one finger or the assembly stops"""
import re
try:
    import pya
except ImportError:
    import klayout.db as pya
import padlib

def parse_vdd(def_text):
    sn = def_text.split('SPECIALNETS', 1)[1].split('END SPECIALNETS')[0]
    rings_v, rings_h, rails = [], [], []
    for net in re.split(r'\n\s*-\s+', sn)[1:]:
        if net.split()[0] != 'VDD': continue
        for lay, w, x1, y1, x2, y2 in re.findall(r'(metal\d)\s+(\d+)\s+\+\s+SHAPE\s+\w+\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(\*|-?\d+)\s+(\*|-?\d+)\s*\)', net):
            w = int(w) / 1000.0; x1 = int(x1) / 1000.0; y1 = int(y1) / 1000.0
            x2 = x1 if x2 == '*' else int(x2) / 1000.0; y2 = y1 if y2 == '*' else int(y2) / 1000.0
            if w >= 29:
                if lay == 'metal2' and abs(x1 - x2) < 1e-6: rings_v.append((x1, min(y1, y2), max(y1, y2), w))
                elif lay == 'metal1' and abs(y1 - y2) < 1e-6: rings_h.append((y1, min(x1, x2), max(x1, x2), w))
            elif lay == 'metal1' and abs(y1 - y2) < 1e-6 and w < 10:
                rails.append((y1, min(x1, x2), max(x1, x2), w))
    return rings_v, rings_h, sorted(rails)

def apply(L, core, top, frame, d, G, r_m1_extra, pins_die, layers, zones_m1=None, allow_float=False):
    """-> (Region of fingers in chip coordinates, report text).  Modifies the core cell (VDD ring removed)."""
    M1, M2 = layers; dbu = L.dbu; ORGX, ORGY = G['orgx'], G['orgy']; DX = G['die_x']; FS = G['frame_size']
    def U(v): return int(round(v / dbu))
    def BOX(x1, y1, x2, y2): return pya.Box(U(x1), U(y1), U(x2), U(y2))
    rv, rh, rails = parse_vdd(d)
    assert len(rv) == 2 and len(rh) == 2 and len(rails) >= 10, 'VDD ring / rails not found in the DEF (rings %d+%d, rails %d)' % (len(rv), len(rh), len(rails))
    e = 0.01
    boxes = [BOX(x - w / 2 - e, y1 - e, x + w / 2 + e, y2 + e) for x, y1, y2, w in rv] + [BOX(x1 - e, y - w / 2 - e, x2 + e, y + w / 2 + e) for y, x1, x2, w in rh]
    n_sh = {'m1': 0, 'm2': 0, 'inst': 0}
    for key, lay in (('m1', M1), ('m2', M2)):
        for s in list(core.shapes(lay).each()):
            if any(b.contains(s.bbox().p1) and b.contains(s.bbox().p2) for b in boxes):
                # metal1 inside the VERTICAL ring box is a rail end (kept); only the horizontal ring boxes carry metal1 of the ring
                if key == 'm1' and not any(b.contains(s.bbox().p1) and b.contains(s.bbox().p2) for b in boxes[2:]): continue
                core.shapes(lay).erase(s); n_sh[key] += 1
    for inst in list(core.each_inst()):
        bb = inst.bbox()
        if any(b.contains(bb.p1) and b.contains(bb.p2) for b in boxes): core.erase(inst); n_sh['inst'] += 1
    # fingers
    band = G['frame_vdd_band_chip']; band_l = band[1]; band_r = FS - band[1]
    frame_m1 = pya.Region(frame.begin_shapes_rec(M1)).merged()
    all_m1 = (pya.Region(top.begin_shapes_rec(M1)) + r_m1_extra).merged()
    rows = {(s, round(y, 3)) for s, y in padlib.finger_rows(G, pins_die)}
    fingers = pya.Region(); n_f = {'left': 0, 'right': 0}; skipped = []; per_rail = {}
    for y, x1, x2, w in rails:
        yc = y + ORGY
        for side in ('left', 'right'):
            if (side, round(y, 3)) not in rows: skipped.append((side, round(y, 1), 'pin row')); continue
            if side == 'left': xa, xb = band_l, x1 + ORGX + padlib.FINGER['overlap']; probe = BOX(band_l, yc - 4.75, x1 + ORGX, yc + 4.75); xin = BOX(band_l - 1.5, yc - 3.5, band_l - 0.5, yc + 3.5)
            else:              xa, xb = x2 + ORGX - padlib.FINGER['overlap'], band_r; probe = BOX(x2 + ORGX, yc - 4.75, band_r, yc + 4.75); xin = BOX(band_r + 0.5, yc - 3.5, band_r + 1.5, yc + 3.5)
            assert (pya.Region(xin) - frame_m1).is_empty(), 'no frame VDD band at the %s end of the rail y=%.1f' % (side, y)
            if not (all_m1 & pya.Region(probe)).is_empty(): skipped.append((side, round(y, 1), 'metal1 in the way')); continue
            fingers.insert(BOX(xa - 1.0 if side == 'left' else xa, yc - 3.5, xb if side == 'left' else xb + 1.0, yc + 3.5)); n_f[side] += 1; per_rail[round(y, 3)] = per_rail.get(round(y, 3), 0) + 1
    # strips inside the frame VDD band (one per side) join the fingers inside the core cell
    sl = BOX(band_l - 12.4, 0, band_l - 0.5, 1); sr = BOX(band_r + 0.5, 0, band_r + 12.4, 1)
    ys_f = [y for y, x1, x2, w in rails]
    y_lo = min(ys_f) + ORGY - 3.5; y_hi = max(ys_f) + ORGY + 3.5
    strips = pya.Region(BOX(band_l - 12.4, y_lo, band_l - 0.5, y_hi)) + pya.Region(BOX(band_r + 0.5, y_lo, band_r + 12.4, y_hi))
    assert (strips - frame_m1).is_empty(), 'the VDD strips do not lie inside the frame VDD band (frame metal1 has a gap there): %s' % (strips - frame_m1).bbox()
    floating = [y for y, x1, x2, w in rails if per_rail.get(round(y, 3), 0) == 0]
    assert allow_float or not floating, 'VDD rails without any finger (would float): y(die) = %s ... skipped: %s' % ([round(v, 1) for v in floating[:6]], skipped[:6])
    if zones_m1 is not None:
        zr = pya.Region()
        for side, y, z in padlib.finger_zones(G, pins_die): zr.insert(BOX(z[0] + ORGX, z[1] + ORGY, z[2] + ORGX, z[3] + ORGY))
        die = pya.Region(BOX(ORGX, ORGY, ORGX + DX, ORGY + G['die_y']))
        out = (fingers & die) - zr
        assert out.is_empty(), 'a VDD finger lies outside the metal1 router keep-out zones (the router could have wired there): %s' % out.bbox()
    # into the core cell (cell coordinates = die coordinates = chip - origin); the VDD label moves onto the left strip
    core_reg = (fingers + strips).merged(); core_reg.move(-U(ORGX), -U(ORGY))
    core.shapes(M1).insert(core_reg)
    lab = L.layer(8, 7); lab2 = L.layer(10, 7); nlab = 0
    for s_ in list(core.shapes(lab2).each()):
        if s_.is_text() and s_.text_string.upper() == 'VDD': core.shapes(lab2).erase(s_); nlab += 1
    ys_mid = [y for y, x1, x2, w in rails][len(rails) // 2]
    core.shapes(lab).insert(pya.Text('VDD', U(band_l - 6.5 - ORGX), U(ys_mid)))
    n_pin = sum(1 for s in skipped if s[2] == 'pin row'); n_way = len(skipped) - n_pin
    rep = ('VDD ring removed from the core: %(m1)d metal1 + %(m2)d metal2 shapes + %(inst)d via cells deleted;  %(l)d left + %(r)d right fingers for %(n)d VDD rails '
           '(not drawn: %(p)d next to a pin, %(w)d with metal1 in the way)') % dict(m1=n_sh['m1'], m2=n_sh['m2'], inst=n_sh['inst'], l=n_f['left'], r=n_f['right'], n=len(rails), p=n_pin, w=n_way)
    return fingers, rep
