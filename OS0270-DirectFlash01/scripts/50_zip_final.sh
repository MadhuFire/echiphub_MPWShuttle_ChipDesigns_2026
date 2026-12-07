#!/bin/bash
# Final zip, AFTER-STA files only. Reads everything, writes only the zip in ~/Downloads.
. "$(dirname "$0")/env.sh"
OUT=$HOME/Downloads/DirectFlash01_FINAL_afterSTA_05122026.zip
[ -e "$OUT" ] && die "$OUT exists already: move it away first"
command -v zip >/dev/null || die "zip is missing: sudo apt install zip"
B=$(basename "$PD"); P=$(dirname "$PD"); E=$B/eco_timing_q2
SUB=df_submission/OS0270_DirectFlash01_05122026_v1; CH=df_chip/run_0512_111817
[ -s "$HOME/$SUB/OS0270_DirectFlash01_05122026_v1.gds" ] || die "final GDS not found"
[ -s "$HOME/$CH/OS0270.gds" ] || die "chip run not found"
for f in directflash_rt_eco.def directflash_rt_sim.v sta/wns_report.txt sta/tns_report.txt spef; do [ -e "$PD/eco_timing_q2/$f" ] || die "missing eco_timing_q2/$f"; done
echo "STA of the final routing: wns $(cat $PD/eco_timing_q2/sta/wns_report.txt) / tns $(cat $PD/eco_timing_q2/sta/tns_report.txt)"
# 1) the design folder: RTL, synthesis, placement, CTS, routing, reports (no old attempts, no old STA, no *.pre_timing_eco)
cd "$P" && zip -r -q "$OUT" "$B" -x "$B/eco_timing*" "$B/runs/RUN/tmp/*" "$B/runs/RUN/results/sta/*" "$B/runs/RUN/results/spef/*" "*.pre_timing_eco" "*.attempt_*" "*__pycache__*" || die "zip step 1 failed"
# 2) the final ECO result with its STA and SPEF (only the after-STA files)
zip -r -q -g "$OUT" "$E" -x "$E/directflash_rt_route1_original.def" "$E/drc_route1.rpt" "$E/directflash_rt_perf_in.def" "$E/*route1*" "*.attempt_*" || die "zip step 2 failed"
# 3) final chip assembly (GDS, LVS, DRC) and the submission folder
cd "$HOME" && zip -r -q -g "$OUT" "$SUB" "$CH" -x "*__pycache__*" || die "zip step 3 failed"
# 4) the flow scripts and tools
cd "$K" && zip -r -q -g "$OUT" scripts tools -x "*__pycache__*" || die "zip step 4 failed"
# 5) README
R=$(mktemp -d)
cat > $R/README_FINAL.txt <<TXT
DirectFlash01 (OS0270) - final files after timing ECO and STA, $(date +%d-%m-%Y)
GDS: OS0270_DirectFlash01_05122026_v1.gds  md5 $(md5sum $HOME/$SUB/OS0270_DirectFlash01_05122026_v1.gds | cut -d' ' -f1)
DRC 0, LVS match, STA (typical corner) wns $(cat $PD/eco_timing_q2/sta/wns_report.txt) tns $(cat $PD/eco_timing_q2/sta/tns_report.txt)
project_directflash/   RTL, synthesis, placement, CTS, routing, reports (runs/RUN) ; eco_timing_q2 = final routing + SPEF + STA
df_submission/         files uploaded to the portal ;  df_chip/ = chip assembly, DRC, LVS
scripts/ tools/        flow scripts
TXT
(cd $R && zip -q -g "$OUT" README_FINAL.txt)
echo "=== must print NOTHING between these lines (no before-STA or attempt files):"
unzip -Z1 "$OUT" | grep -E "pre_timing_eco|attempt|04122026|route1|results/sta/|results/spef/|perf_in"
echo "=== end"
unzip -tq "$OUT"; echo "=== top folders in the zip"; unzip -Z1 "$OUT" | cut -d/ -f1-3 | sort -u | head -50
ls -l "$OUT"; [ $(stat -c %s "$OUT") -gt 95000000 ] && echo "WARNING: over 95 MB. GitHub refuses single files over 100 MB"
