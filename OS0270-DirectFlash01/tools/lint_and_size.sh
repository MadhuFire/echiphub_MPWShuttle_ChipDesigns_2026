#!/bin/sh
# Generic-gate size estimate + structural check with Yosys (NOT the real SCL numbers; real ones come from the OpenLane synthesis report).
# Usage: sh tools/lint_and_size.sh   (run from the asic_pack folder)
yosys -q -p "read_verilog -sv rtl/df_uart_rx.v rtl/df_uart_tx.v rtl/df_spi_master.v rtl/df_flash_seq.v rtl/df_core.v rtl/directflash_core.v; hierarchy -check -top directflash_core; proc; opt -nodffe -nosdff; check -assert; synth -top directflash_core -flatten; dfflegalize -cell \$_DFF_P_ 01; abc -g AND,NAND,OR,NOR,XOR,XNOR,MUX; opt_clean; tee -o /tmp/size_stat.txt stat" && cat /tmp/size_stat.txt | grep -E "cells|\\\$_" 
