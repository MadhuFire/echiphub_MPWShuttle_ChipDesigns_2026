#!/usr/bin/env python3
"""Concatenate rtl/*.v into ONE file (SCL's scripts read 1_RTL/$DESIGN_NAME.v and compile only that file).
Order: leaf modules first, top (directflash_core) last. Output: openlane/project_directflash/1_RTL/directflash.v"""
import hashlib
order = ['df_uart_rx.v', 'df_uart_tx.v', 'df_spi_master.v', 'df_flash_seq.v', 'df_core.v', 'directflash_core.v']
out = ['// GENERATED FILE - DO NOT EDIT. Source: rtl/*.v (see docs/TRACKING.md). Regenerate with tools/sync_rtl.sh\n']
for f in order:
    t = open('rtl/' + f).read()
    out.append(f'\n// ======== begin {f} (md5 {hashlib.md5(t.encode()).hexdigest()[:8]}) ========\n' + t + f'\n// ======== end {f} ========\n')
open('openlane/project_directflash/1_RTL/directflash.v', 'w').write(''.join(out))
print('wrote openlane/project_directflash/1_RTL/directflash.v')
