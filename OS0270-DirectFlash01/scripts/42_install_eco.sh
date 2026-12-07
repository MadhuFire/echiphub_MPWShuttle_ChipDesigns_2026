#!/bin/bash
# Installs the timing-ECO result into runs/RUN/results/routing so that steps 6-8 (core GDS/DRC/LVS, assembly, submission) use it.
# Usage: bash scripts/42_install_eco.sh [eco_folder]      (default eco_timing_p3)
# Safe: (1) checks the ECO is clean (router DRC empty, STA wns/tns >= 0, netlist equivalence), (2) backs up the whole runs folder to
# ~/ARCHIVE_DF first (refuses if that backup name exists), (3) never deletes: the old files stay in the same folder as *.pre_timing_eco.
. "$(dirname "$0")/env.sh"
ED=${1:-eco_timing_p3}; E=$PD/$ED; R=$PD/runs/RUN/results/routing
for f in directflash_rt_eco.def directflash_rt_sim.v directflash_rt_pwr.v drc_eco.rpt sta/wns_report.txt sta/tns_report.txt; do [ -e "$E/$f" ] || die "missing $E/$f (run the sta step on $ED first)"; done
[ -s "$E/drc_eco.rpt" ] && die "$E/drc_eco.rpt is not empty: the ECO result has router DRC violations"
awk '{ if ($2+0 < -0.001) exit 1 }' "$E/sta/wns_report.txt" "$E/sta/tns_report.txt" || die "STA wns/tns of $ED is negative"
echo "STA: $(cat $E/sta/wns_report.txt) / $(cat $E/sta/tns_report.txt)"
SUF=""; [ -e "$R/directflash_rt_sim.v.pre_timing_eco" ] && SUF=".pre_timing_eco"   # an ECO was installed before: the .pre_timing_eco files stay the ORIGINAL
python3 "$K/tools/check_eco_equiv.py" "$R/directflash_rt_sim.v$SUF" "$E/directflash_rt_sim.v" | tail -3 | tee /tmp/eq1.txt; grep -q "EQUIVALENCE: OK" /tmp/eq1.txt || die "sim netlist equivalence failed"
python3 "$K/tools/check_eco_equiv.py" "$R/directflash_rt_pwr.v$SUF" "$E/directflash_rt_pwr.v" | tail -3 | tee /tmp/eq2.txt; grep -q "EQUIVALENCE: OK" /tmp/eq2.txt || die "pwr netlist equivalence failed"
python3 "$K/tools/check_routed.py" "$E/directflash_rt_eco.def" "$E/drc_eco.rpt" | tail -1 | grep -q "ALL OK" || die "check_routed failed on the ECO DEF"
python3 "$K/tools/check_short.py" "$E/directflash_rt_eco.def" "$PDK_ROOT/$PDK/libs.ref/digital_cp8d/lef/core_cp8d.lef" | tail -3 | tee /tmp/sh1.txt; grep -q "SHORT CHECK: OK" /tmp/sh1.txt || die "short check failed on the ECO DEF (wires of different nets overlap)"
B=$HOME/ARCHIVE_DF/runs_before_timing_eco_$(date +%d%m_%H%M%S); [ -e "$B" ] && die "$B exists"
mkdir -p $HOME/ARCHIVE_DF && cp -a "$PD/runs" "$B" && echo "backup of the whole runs folder: $B" || die "backup failed"
cd "$R" || die "no $R"
T=$(date +%H%M%S)
for f in directflash_rt.def directflash_rt_sim.v directflash_rt_pwr.v drc.rpt; do if [ -n "$SUF" ]; then mv "$f" "$f.attempt_$T" || die "mv $f"; else mv "$f" "$f.pre_timing_eco" || die "mv $f"; fi; done
cp "$E/directflash_rt_eco.def" directflash_rt.def; cp "$E/directflash_rt_sim.v" directflash_rt_sim.v; cp "$E/directflash_rt_pwr.v" directflash_rt_pwr.v; cp "$E/drc_eco.rpt" drc.rpt
ls -l "$R" | grep -E "directflash_rt|drc.rpt"
echo "installed. The original files stay as *.pre_timing_eco (earlier attempts as *.attempt_*). Next: bash scripts/10_core_gds_cdl.sh"
