# ECO re-route (written by scripts/40_eco_reroute.sh)
set D /openlane/designs/project_scl_cp8d/project_directflash/eco_timing_q2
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
