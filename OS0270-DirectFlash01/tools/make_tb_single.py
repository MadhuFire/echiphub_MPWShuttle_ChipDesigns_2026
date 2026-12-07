#!/usr/bin/env python3
"""SCL's simulation scripts compile exactly ONE testbench file. This builds them from sim/*.v:
  2_iverilog_prelayout/tb_prelay_sim/tb_directflash.v    RTL sim (real ASIC config)           TB_VERILOG_FILE=tb_directflash
  4B_synthesis_netlist_sim/tb_prelay_sim/tb_directflash.v  post-synthesis netlist sim (reduced test list)
  6_iverilog_postlayout/tb_postlay_sim/tb_directflash.v    post-layout netlist sim (reduced test list)
Netlists have their parameters baked in, so the gate-level TB instantiates the DUT WITHOUT parameter overrides
(real ASIC defaults: 12 MHz, SPI 1 MHz, tick 2^12, CW=7, 16-byte buffer)."""
import re
tb = open('sim/tb_asic.v').read()
model = open('sim/spi_nor_model.v').read()
# real-configuration defaults
real = (tb.replace('parameter CLKHZ = 1_152_000;', 'parameter CLKHZ = 12_000_000;')
          .replace('parameter SPIHZ = 288_000; ', 'parameter SPIHZ = 1_000_000;')
          .replace('parameter TKB   = 8;', 'parameter TKB   = 12;'))
assert real != tb
rtl_tb = model + '\n' + real.replace('module tb_asic;', 'module tb_directflash;')
open('openlane/project_directflash/2_iverilog_prelayout/tb_prelay_sim/tb_directflash.v', 'w').write(rtl_tb)
# gate-level variant: no parameter override, and a shorter test list (gate sim is slow)
g = real.replace('module tb_asic;', 'module tb_directflash;')
g = re.sub(r'directflash_core #\(.*?\) dut \(', 'directflash_core dut (', g, flags=re.S)
cut = g.index('        $display("[3] other commands");')
end = g.index('        $display("[10] model strictness");')
g = g[:cut] + g[end:]
gate_tb = model + '\n' + g
for d in ('4B_synthesis_netlist_sim/tb_prelay_sim', '6_iverilog_postlayout/tb_postlay_sim'):
    open(f'openlane/project_directflash/{d}/tb_directflash.v', 'w').write(gate_tb)
print('wrote 3 testbenches')
