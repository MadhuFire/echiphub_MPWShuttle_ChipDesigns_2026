#!/usr/bin/env python3
"""Logical-equivalence check of the timing ECO (plain python3).
   python3 check_eco_equiv.py <original_netlist.v> <eco_netlist.v>
Every pin of every original instance (except the deleted INVR00 _3328_) must be connected, in the ECO netlist, to the same net
or to its ECO replacement (eco_rst_n1..3 = _0523_, eco_mx_out = _1717_).  The new cells must be the 4 INVR03 (IN1=r2, OUT1=reset nets)
and one MX2100 with the same D0/D1/S as _4872_.  Exit 0 only if everything matches."""
import re, sys

def load(f):
    v = open(f).read(); m = {}
    for mm in re.finditer(r'\n[ \t]*(\w+)[ \t]+(\\?\S+)[ \t]*\((.*?)\);', v, re.S):
        mac, name, body = mm.groups()
        if mac in ('module', 'input', 'output', 'wire', 'assign'): continue
        m[name] = (mac, {p: n.strip() for p, n in re.findall(r'\.(\w+)\(\s*([^)]*?)\s*\)', body)})
    return m

a = load(sys.argv[1]); b = load(sys.argv[2])
canon = lambda n: {'eco_rst_n1': '_0523_', 'eco_rst_n2': '_0523_', 'eco_rst_n3': '_0523_', 'eco_mx_out': '_1717_'}.get(n, n)
bad = 0
for k, (mac, pins) in a.items():
    if k == '_3328_':
        if k in b: print('PROBLEM: _3328_ still present'); bad += 1
        continue
    if k not in b: print('PROBLEM: instance missing', k); bad += 1; continue
    if b[k][0] != mac: print('PROBLEM: macro changed', k); bad += 1; continue
    for p, n in pins.items():
        if p not in b[k][1] or canon(b[k][1][p]) != n: bad += 1; print('PROBLEM', k, p, n, b[k][1].get(p))
new = [k for k in b if k not in a]
exp = {'eco_rst_0', 'eco_rst_1', 'eco_rst_2', 'eco_rst_3', 'eco_mx_0'}
if set(new) != exp: print('PROBLEM: new instances are', new); bad += 1
for k in ('eco_rst_0', 'eco_rst_1', 'eco_rst_2', 'eco_rst_3'):
    if k in b and (b[k][0] != 'INVR03' or b[k][1].get('IN1') != 'r2'): print('PROBLEM', k, b[k]); bad += 1
if 'eco_mx_0' in b:
    o = a['_4872_'][1]; n = b['eco_mx_0'][1]
    if b['eco_mx_0'][0] != 'MX2100' or any(n.get(p) != o[p] for p in ('S', 'D0', 'D1')): print('PROBLEM eco_mx_0', n, o); bad += 1
print('instances: original %d, eco %d, new %d, problems %d' % (len(a), len(b), len(new), bad))
print('ECO EQUIVALENCE: ' + ('OK' if bad == 0 else 'FAILED'))
sys.exit(1 if bad else 0)
