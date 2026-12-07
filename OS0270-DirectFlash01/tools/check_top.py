# klayout -b -r tools/check_top.py -rd gds=<file> -rd top=OS0270 : the only top cell is <top>, lower-left corner (0,0), size printed
try:
    import pya
except ImportError:
    import klayout.db as pya
g = globals().get('gds'); top = globals().get('top', 'OS0270')
ly = pya.Layout(); ly.read(g); tops = [c.name for c in ly.top_cells()]
bb = ly.top_cell().bbox(); d = ly.dbu
print("top cells:", tops, " dbu:", d, " bbox um: %g %g %g %g" % (bb.left * d, bb.bottom * d, bb.right * d, bb.top * d))
ok = tops == [top] and bb.left == 0 and bb.bottom == 0
print("TOP CHECK:", "OK" if ok else "FAILED (top cell must be exactly %s, lower-left at 0,0)" % top)
