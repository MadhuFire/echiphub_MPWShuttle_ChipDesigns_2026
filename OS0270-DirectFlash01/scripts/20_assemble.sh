#!/bin/bash
# Chip assembly + full-chip DRC + LVS.  Each run writes to its own new folder ~/df_chip/run_<time>/ (nothing is overwritten).
. "$(dirname "$0")/env.sh"
L=$PD/5_klayout/lvs_drc; R=$PD/runs/RUN/results/routing
for f in "$L/directflash_core.gds" "$L/directflash_core.cdl" "$L/core_iolib_cp8d.cdl" "$R/directflash_rt.def" "$K/chip/frame5mmx5mm.gds" "$K/chip/frame5mmx5mm.cdl" "$K/chip/id_block_OS0270_SN.gds"; do [ -s "$f" ] || die "missing $f"; done
W=$HOME/df_chip/run_$(date +%d%m_%H%M%S); mkdir -p "$W" && cd "$W" || die "cannot create $W"
cp "$L/directflash_core.gds" "$L/directflash_core.cdl" "$L/core_iolib_cp8d.cdl" "$R/directflash_rt.def" .
cp "$K/chip/frame5mmx5mm.gds" "$K/chip/frame5mmx5mm.cdl" .; cp "$K/chip/id_block_OS0270_SN.gds" id_block.gds
echo "=== inputs"; md5sum directflash_core.gds directflash_core.cdl directflash_rt.def
echo "=== assembly"
klayout -b -r "$K/tools/assemble_chip.py" -rd frame=frame5mmx5mm.gds -rd frame_cdl=frame5mmx5mm.cdl -rd iolib_cdl=core_iolib_cp8d.cdl \
  -rd core=directflash_core.gds -rd core_cdl=directflash_core.cdl -rd core_def=directflash_rt.def -rd idblk=id_block.gds \
  -rd geom="$K/chip/geometry.json" -rd out=$SN.gds -rd out_cdl=$SN.cdl 2>&1 | grep -v '^$' | tee assembly.log | tail -30
[ -s $SN.gds ] && [ -s $SN.cdl ] || die "assembly did not produce $SN.gds / $SN.cdl (see messages above; send them to me)"
echo "=== full-chip DRC"
klayout -b -rd input=$SN.gds -rd top_cell=$SN -rd report1=${SN}_drc.lyrdb -r "$DRCDECK" > drc_run.log 2>&1
echo "DRC items: $(grep -c '<item>' ${SN}_drc.lyrdb)   (expected 0)"
echo "=== full-chip LVS"
klayout -b -rd input=$SN.gds -rd top_cell=$SN -rd schematic1=$SN.cdl -rd report=$SN.lvsdb -r "$LVSDECK" > lvs_run.log 2>&1
grep -E "Congratulations|ERROR|do not match|mismatch" lvs_run.log | head -5
echo "=== outputs in $W"; ls -l $SN.gds $SN.cdl ${SN}_drc.lyrdb $SN.lvsdb; md5sum $SN.gds $SN.cdl
echo "$W" > $HOME/df_chip/LAST_RUN
echo "EXPECT: DRC items 0 and 'Congratulations! Netlists match.'  Then: bash scripts/30_make_submission.sh"
