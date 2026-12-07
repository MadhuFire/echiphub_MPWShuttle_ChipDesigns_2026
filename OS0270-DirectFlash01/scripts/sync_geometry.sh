#!/bin/bash
# Run ONLY if tools/check_pdn.py printed "<<< DIFFERS" after FLOW step 2: takes the real power-ring position from the PDN DEF, rewrites chip/geometry.json (two numbers),
# regenerates the router keep-out zones and copies them into the installed project. Nothing else changes. Usage: bash scripts/sync_geometry.sh
. "$(dirname "$0")/env.sh"
DEFP=$PD/runs/RUN/results/floorplan/directflash_pdn.def; [ -s "$DEFP" ] || die "no $DEFP (FLOW step 2 not finished)"
cd "$K" && cp chip/geometry.json chip/geometry.json.bak_$(date +%H%M%S) && python3 tools/sync_geometry.py "$DEFP" || die "sync failed"
klayout -b -r tools/gen_pins.py -rd frame=chip/frame5mmx5mm.gds 2>&1 | grep -E "wrote|zone|Error|assert"
for f in keepout_alloc.tcl pins_alloc.tcl; do cp "$K/openlane/project_directflash/3_src/$f" "$PD/3_src/$f" || die "copy $f"; done
python3 tools/check_pdn.py "$DEFP" && echo "geometry synced: continue with FLOW step 3"
