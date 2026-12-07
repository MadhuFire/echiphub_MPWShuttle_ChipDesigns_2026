#!/bin/bash
# Step after routing: core GDS + core CDL from the routed DEF, then core DRC and core LVS.
# Refuses to overwrite: files already in 5_klayout/lvs_drc are first moved to 5_klayout/lvs_drc/old_<time>/.
. "$(dirname "$0")/env.sh"
R=$PD/runs/RUN/results/routing; L=$PD/5_klayout/lvs_drc; D=$PD/5_klayout/script
for f in directflash_rt.def directflash_rt_pwr.v; do [ -s "$R/$f" ] || die "missing $R/$f (routing not finished?)"; done
python3 "$K/tools/check_routed.py" "$R/directflash_rt.def" "$R/drc.rpt" || die "routed-DEF check failed: send me the output"
for f in directflash_core.gds directflash_core.cdl; do [ -e "$L/$f" ] && { mkdir -p "$L/old_$(date +%H%M%S)" && mv "$L/$f" "$L/old_$(date +%H%M%S)/" ; }; done
cd "$D"
python3 verilog2spice.py -spice "$L/core_iolib_cp8d.cdl" -verilog "$R/directflash_rt_pwr.v" -output "$L/directflash_core.cdl" -pos_pwr VDD -neg_pwr GROUND -delimiter || die "verilog2spice failed"
klayout -b -zz -rd in_def="$R/directflash_rt.def" -rd out_gds="$L/directflash_core.gds" -r def2gds.py || die "def2gds failed"
cd "$L"
echo "=== core DRC"
klayout -b -rd input=directflash_core.gds -rd top_cell=directflash_core -rd report1=directflash_core_drc.lyrdb -r "$DRCDECK" > core_drc_run.log 2>&1
echo "core DRC items: $(grep -c '<item>' directflash_core_drc.lyrdb)   (expected 0)"
echo "=== core LVS"
klayout -b -rd input=directflash_core.gds -rd top_cell=directflash_core -rd schematic1=directflash_core.cdl -rd report=directflash_core.lvsdb -r "$LVSDECK" > core_lvs_run.log 2>&1
grep -E "Congratulations|ERROR|mismatch|do not match" core_lvs_run.log | head
ls -l directflash_core.gds directflash_core.cdl directflash_core_drc.lyrdb directflash_core.lvsdb; md5sum directflash_core.gds directflash_core.cdl
echo "EXPECT: core DRC items 0, and 'Congratulations! Netlists match.'  If not: STOP, send me core_drc_run.log / core_lvs_run.log (last 40 lines)."
