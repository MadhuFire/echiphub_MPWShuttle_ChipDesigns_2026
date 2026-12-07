#!/bin/bash
# ECO: the router left a few DRC violations. Re-route ONLY the nets around them (everything else frozen). Needs the routed DEF + drc.rpt of FLOW.md step 4.
# Usage: bash scripts/40_eco_reroute.sh        Result: $PD/eco/directflash_rt_eco.def + $PD/eco/drc_eco.rpt (the original routing is NOT touched)
# Core-DRC mode: ECO_DRC=$PD/5_klayout/lvs_drc/directflash_core_drc.lyrdb ECO_MARGIN=1.6 bash scripts/40_eco_reroute.sh   (re-routes the nets next to the PDK-rule markers)
# Option: ECO_MAXSPAN=100000 bash scripts/40_eco_reroute.sh   also re-routes the long nets that are named in drc.rpt
# OpenROAD cannot re-read the wiring of a few nets ("pin not visited"): after a failed try their names are added to $E/eco_extra_rip.txt and they are re-routed too (up to 6 tries).
. "$(dirname "$0")/env.sh"
R=$PD/runs/RUN/results/routing; E=$PD/eco
[ -s "$R/directflash_rt.def" ] && [ -e "$R/drc.rpt" ] || die "no routed DEF / drc.rpt in $R"
docker ps -a --format '{{.Names}}' | grep -qx mceco && die "container mceco exists: docker ps -a ; if it is not running: docker rm mceco"
mkdir -p "$E"
[ -s "$E/directflash_rt_route1_original.def" ] || cp "$R/directflash_rt.def" "$E/directflash_rt_route1_original.def"
[ -e "$E/drc_route1.rpt" ] || cp "$R/drc.rpt" "$E/drc_route1.rpt"
cat > "$E/eco_route.tcl" <<'EOF'
# ECO re-route (written by scripts/40_eco_reroute.sh)
set D /openlane/designs/project_scl_cp8d/project_directflash/eco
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
EOF
for try in 1 2 3 4 5 6; do
  python3 "$K/tools/eco_gen.py" "$E/directflash_rt_route1_original.def" "${ECO_DRC:-$E/drc_route1.rpt}" "$PDK_ROOT/$PDK/libs.ref/digital_cp8d/lef/core_cp8d.lef" "$E" ${ECO_MARGIN:-4} || die "eco_gen failed"
  rm -f "$E/directflash_rt_eco.def" "$E/drc_eco.rpt"
  echo "ECO route, try $try (foreground). Do not close this terminal."
  docker run --rm --name mceco -v "$OL":/openlane -v "$OL/designs":/openlane/install -v "$HOME":"$HOME" -v "$PDK_ROOT":"$PDK_ROOT" \
    -e PDK_ROOT="$PDK_ROOT" -e PDK="$PDK" --user "$(id -u):$(id -g)" --network host --security-opt seccomp=unconfined \
    ghcr.io/the-openroad-project/openlane:ff5509f65b17bfa4068d5336495ab1718987ff69-amd64 \
    bash -c 'openroad -exit /openlane/designs/project_scl_cp8d/project_directflash/eco/eco_route.tcl' 2>&1 | tee "$E/eco.log" | grep -E "ECO|Number of violations|Start [0-9]+(st|nd|rd|th) optimization|Error|ERROR"
  [ -s "$E/directflash_rt_eco.def" ] && break
  grep -oE "Error: .* [0-9]+ pin not visited" "$E/eco.log" | sed -E 's/^Error: (.*) [0-9]+ pin not visited$/\1/' >> "$E/eco_extra_rip.txt"
  [ -f "$E/eco_extra_rip.txt" ] && sort -u "$E/eco_extra_rip.txt" -o "$E/eco_extra_rip.txt"
  echo "try $try failed. Nets OpenROAD cannot re-read, now re-routed too:"; tr '\n' ' ' < "$E/eco_extra_rip.txt" 2>/dev/null; echo
done
[ -s "$E/directflash_rt_eco.def" ] || die "no ECO DEF was written: send me the last 30 lines of $E/eco.log"
echo "---- check of the ECO result"
python3 "$K/tools/check_routed.py" "$E/directflash_rt_eco.def" "$E/drc_eco.rpt"
echo "If it says ROUTED DEF CHECK: ALL OK, send me that line. Nothing in runs/RUN was changed."
