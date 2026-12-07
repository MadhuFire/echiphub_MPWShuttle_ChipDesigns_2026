#!/usr/bin/env python3
"""Consistency check: ports of directflash_core.v  <->  pin_order.cfg  <->  docs/PIN_MAP.md.  Run from asic_pack/:  python3 tools/check_pins.py"""
import re, sys
rtl = open('rtl/directflash_core.v').read()
start = rtl.index('module directflash_core')
start = rtl.index(') (', start) + 3          # end of the parameter list
hdr = rtl[start:rtl.index('\n);', start)]  # the port list
ports = {}
for m in re.finditer(r'\b(input|output)\s+(?:wire|reg)\s*(\[(\d+):(\d+)\])?\s*(\w+)', hdr):
    d, _, hi, lo, name = m.groups()
    if hi is None: ports[name] = d
    else:
        for i in range(int(lo), int(hi) + 1): ports[f'{name}[{i}]'] = d
cfg = []
for l in open('openlane/project_directflash/pin_order.cfg'):
    l = l.strip()
    if l and not l.startswith('#') and not l.startswith('@'): cfg.append(l.replace('\\', ''))
pm = open('docs/PIN_MAP.md').read()
bad = 0
for p in sorted(ports):
    if p not in cfg: print('MISSING in pin_order.cfg:', p); bad += 1
    base = p.split('[')[0]
    if f'`{p}`' not in pm and f'`{base}[' not in pm and f'`{base}`' not in pm: print('MISSING in PIN_MAP.md:', p); bad += 1
for c in cfg:
    if c not in ports: print('EXTRA in pin_order.cfg (not a port):', c); bad += 1
if len(cfg) != len(set(cfg)): print('DUPLICATE in pin_order.cfg'); bad += 1
print(f'{len(ports)} ports in RTL, {len(cfg)} in pin_order.cfg ->', 'OK' if not bad else f'{bad} PROBLEM(S)')
sys.exit(1 if bad else 0)
