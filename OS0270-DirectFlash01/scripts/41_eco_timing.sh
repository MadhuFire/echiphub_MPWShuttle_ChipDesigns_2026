#!/bin/bash
# TIMING ECO (post-route STA found setup violations: one INVR00 drives the 204-load reset net, one MX2100 drives a 56-load net).
#   bash scripts/41_eco_timing.sh route    builds the ECO (4 INVR03 for the reset, 1 extra MX2100), re-routes ONLY the 10 affected nets
#   bash scripts/41_eco_timing.sh fix [src_folder [new_folder]]      2nd pass: re-routes only the nets next to the DRC violations left by "route" (new folder eco_timing_p2)
#   bash scripts/41_eco_timing.sh sta [eco_timing|eco_timing_p2]   parasitics + STA on that ECO result
# Everything goes into a NEW folder $PD/eco_timing. runs/RUN is NOT touched (the script refuses to overwrite anything).
. "$(dirname "$0")/env.sh"
MODE=${1:-route}
ED=eco_timing; [ "$MODE" = fix ] && ED=${3:-eco_timing_p2}; [ "$MODE" = sta ] && ED=${2:-eco_timing}
R=$PD/runs/RUN/results/routing; E=$PD/$ED; OLD=/openlane/designs/project_scl_cp8d/project_directflash
LEF=$PDK_ROOT/$PDK/libs.ref/digital_cp8d/lef/core_cp8d.lef
IMG=ghcr.io/the-openroad-project/openlane:ff5509f65b17bfa4068d5336495ab1718987ff69-amd64
dk(){ docker run --rm --name dfeco -v "$OL":/openlane -v "$OL/designs":/openlane/install -v "$HOME":"$HOME" -v "$PDK_ROOT":"$PDK_ROOT" \
  -e PDK_ROOT="$PDK_ROOT" -e PDK="$PDK" --user "$(id -u):$(id -g)" --network host --security-opt seccomp=unconfined $IMG bash -c "$1"; }
docker ps -a --format '{{.Names}}' | grep -qx dfeco && die "container dfeco exists: docker ps -a ; if it is not running: docker rm dfeco"
if [ "$MODE" = route ] || [ "$MODE" = fix ]; then
  P1=$PD/${2:-eco_timing}
  [ "$MODE" = fix ] && { [ -s "$P1/directflash_rt_eco.def" ] && [ -s "$P1/drc_eco.rpt" ] || die "run route first"; }
  [ -s "$R/directflash_rt.def" ] && [ -s "$R/directflash_rt_sim.v" ] || die "no routed DEF / netlist in $R"
  [ -e "$R/directflash_rt.def.pre_timing_eco" ] && [ ! -s "$R/directflash_rt_pwr.v.pre_timing_eco" ] && die "pre_timing_eco files incomplete"
  [ -e "$E" ] && die "$E exists already: move it away first (mv $E ${E}_old_$(date +%H%M))"
  mkdir -p "$E" && cd "$E" || die "cannot create $E"
  if [ "$MODE" = route ]; then
    S=$E/src; mkdir -p "$S"; SUF=""; [ -e "$R/directflash_rt.def.pre_timing_eco" ] && SUF=".pre_timing_eco"
    for f in directflash_rt.def directflash_rt_sim.v directflash_rt_pwr.v; do cp "$R/$f$SUF" "$S/$f" || die "missing $R/$f$SUF"; done
    echo "ECO source = ORIGINAL routing ($R/*$SUF)"
    python3 "$K/tools/eco_perf.py" "$S/directflash_rt.def" "$LEF" "$S" "$E" || die "eco_perf.py failed: send me the output"
    cp directflash_rt_perf_in.def directflash_rt_route1_original.def; cp eco_perf_drc.rpt drc_route1.rpt; MARGIN=0
  else
    cp "$P1/directflash_rt_eco.def" directflash_rt_route1_original.def; cp "$P1/drc_eco.rpt" drc_route1.rpt
    for f in directflash_rt_sim.v directflash_rt_pwr.v; do [ -s "$P1/$f" ] && cp "$P1/$f" .; done; MARGIN=4
  fi
  cat > eco_route.tcl <<'ECOEND'
# ECO re-route (written by scripts/40_eco_reroute.sh)
set D /openlane/designs/project_scl_cp8d/project_directflash/eco_timing
set P $::env(PDK_ROOT)/$::env(PDK)
foreach l [list $P/libs.tech/openlane/digital_cp8d/lef/tech_cp8d.lef $P/libs.ref/digital_cp8d/lef/core_cp8d.lef \
                $P/libs.ref/digital_cp8d/lef/pads_cp8d.lef $P/libs.ref/digital_cp8d/lef/corner_cp8d.lef] { read_lef $l }
read_def $D/directflash_rt_route1_original.def
set db [ord::get_db]
set block [ord::get_db_block]
set tech [$db getTech]
# 1. remove the wiring of the nets to re-route
set f [open $D/eco_rip.txt r]; set cnt 0
while {[gets $f n] >= 0} {
  if {$n eq ""} continue
  set net [$block findNet $n]
  if {$net eq "NULL"} { puts "ECO: net $n not found"; continue }
  set w [$net getWire]
  if {$w ne "NULL"} { odb::dbWire_destroy $w; incr cnt }
}
close $f
puts "ECO: removed wiring of $cnt nets"
# 2. temporary obstructions (all other wiring + metal1 over the cell bodies)
set LY(m1) [$tech findLayer metal1]
set LY(m2) [$tech findLayer metal2]
set LY(cut) [$tech findLayer via]
set obs {}; set nerr 0
set f [open $D/eco_obs.txt r]
while {[gets $f line] >= 0} {
  lassign $line t x1 y1 x2 y2
  if {$LY($t) eq "NULL"} { continue }
  if {[catch {set o [odb::dbObstruction_create $block $LY($t) $x1 $y1 $x2 $y2]} err]} {
    incr nerr; if {$nerr < 4} { puts "ECO: obstruction error: $err" }
  } else { lappend obs $o }
}
close $f
puts "ECO: obstructions created [llength $obs], errors $nerr"
if {[llength $obs] < 1000} { puts "ECO: STOP - obstructions were not created"; exit 1 }
# 3. route
set_global_routing_layer_adjustment metal1 0
set_global_routing_layer_adjustment metal2 0.5
set_routing_layers -signal metal1-metal2 -clock metal1-metal2
global_route -allow_congestion -verbose
detailed_route -droute_end_iter 56 -output_drc $D/drc_eco.rpt -verbose 1
# 4. remove the temporary obstructions, write the result
foreach o $obs { odb::dbObstruction_destroy $o }
write_def $D/directflash_rt_eco.def
puts "ECO: done"
ECOEND
  sed -i "s#project_directflash/eco_timing\$#project_directflash/$ED#" eco_route.tcl; grep -q "project_directflash/$ED\$" eco_route.tcl || die "tcl dir edit failed"
  for try in 1 2 3 4 5 6; do
    ECO_MAXSPAN=100000 python3 "$K/tools/eco_gen.py" "$E/directflash_rt_route1_original.def" "$E/drc_route1.rpt" "$LEF" "$E" $MARGIN || die "eco_gen failed"
    rm -f "$E/directflash_rt_eco.def" "$E/drc_eco.rpt"
    echo "ECO route, try $try (foreground, several minutes). Do not close this terminal."
    dk "openroad -exit $OLD/$ED/eco_route.tcl" 2>&1 | tee "$E/eco.log" | grep -E "ECO|Number of violations|Start [0-9]+(st|nd|rd|th) optimization|Error|ERROR"
    [ -s "$E/directflash_rt_eco.def" ] && break
    grep -oE "Error: .* [0-9]+ pin not visited" "$E/eco.log" | sed -E 's/^Error: (.*) [0-9]+ pin not visited$/\1/' >> "$E/eco_extra_rip.txt"
    [ -f "$E/eco_extra_rip.txt" ] && sort -u "$E/eco_extra_rip.txt" -o "$E/eco_extra_rip.txt"
    echo "try $try failed. Extra nets now re-routed too:"; tr '\n' ' ' < "$E/eco_extra_rip.txt" 2>/dev/null; echo
  done
  [ -s "$E/directflash_rt_eco.def" ] || die "no ECO DEF was written: send me the last 30 lines of $E/eco.log"
  echo "---- check of the ECO result"
  python3 "$K/tools/check_routed.py" "$E/directflash_rt_eco.def" "$E/drc_eco.rpt"
  python3 "$K/tools/check_short.py" "$E/directflash_rt_eco.def" "$LEF" | tail -8
  echo "Next: bash scripts/41_eco_timing.sh sta $ED   (nothing in runs/RUN was changed)"
else
  [ -s "$E/directflash_rt_eco.def" ] || die "run 'route' first"
  [ -e "$E/sta" ] && die "$E/sta exists already (move it away first)"
  T=$PD/3_src
  sed -e "s#runs/RUN/results/routing/\$::env(DESIGN_NAME)_rt.def#$ED/directflash_rt_eco.def#" -e "s#runs/RUN/results/spef#$ED/spef#" "$T/rcx_cp8d.tcl" > "$E/rcx_eco.tcl"
  sed -e "s#runs/RUN/results/routing/\$::env(DESIGN_NAME)_rt_sim.v#$ED/directflash_rt_sim.v#" -e "s#runs/RUN/results/spef/\$::env(DESIGN_NAME)_rt.spef#$ED/spef/directflash_rt.spef#" -e "s#runs/RUN/results/sta#$ED/sta#g" "$T/run_sta.tcl" > "$E/sta_eco.tcl"
  grep -q "$ED/directflash_rt_eco.def" "$E/rcx_eco.tcl" && grep -q "$ED/directflash_rt_sim.v" "$E/sta_eco.tcl" && grep -q "$ED/spef/directflash_rt.spef" "$E/sta_eco.tcl" || die "sed of the rcx/sta scripts failed: send me $T/rcx_cp8d.tcl and $T/run_sta.tcl"
  dk "export DESIGN_DIR=$OLD DESIGN_NAME=directflash DESIGN_TOP_CELL_NAME=directflash_core CLOCK_PERIOD=83; openroad -exit $OLD/$ED/rcx_eco.tcl 2>&1 | tail -3; openroad -exit $OLD/$ED/sta_eco.tcl > $OLD/$ED/sta_run.log 2>&1"
  echo "=== WNS / TNS (EXPECT wns 0.00 and tns 0.00; before the ECO: -32.71 / -1068.25)"; cat "$E/sta/wns_report.txt" "$E/sta/tns_report.txt"
  echo "=== worst slacks"; grep -E "slack" "$E/sta/timing_report.txt"
fi
