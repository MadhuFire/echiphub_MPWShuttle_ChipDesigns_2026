#!/bin/bash
# Step 1. Installs the DirectFlash01 OpenLane project.  The old project folder (if any) is MOVED to ~/ARCHIVE_DF/, never deleted.
# Usage: bash scripts/00_install_project.sh
. "$(dirname "$0")/env.sh"
cd "$K" && md5sum -c MANIFEST.md5 2>&1 | grep -v ': OK$' && die "pack files damaged (list above): unzip again"
echo "pack files: all OK"
if [ -e "$PD" ]; then
  A=$HOME/ARCHIVE_DF/project_directflash_$(date +%d%m_%H%M%S); mkdir -p "$HOME/ARCHIVE_DF"
  mv "$PD" "$A" && echo "old project moved to $A"
fi
cp -a "$K/openlane/project_directflash" "$PD" || die "copy failed"
rm -rf "$PD/runs"; mkdir -p "$PD/4A_synthesis_netlist"
( cd "$K/openlane/project_directflash" && find . -type f | sort | xargs md5sum ) > /tmp/df_a.md5
( cd "$PD" && md5sum -c /tmp/df_a.md5 | grep -v ': OK$' ) && die "installed copy differs"
echo "installed: $PD"; ls "$PD"
echo "pins/zones/config check:"; klayout -b -r "$K/tools/verify_pins_vs_frame.py" -rd frame="$K/chip/frame5mmx5mm.gds" 2>&1 | tee /tmp/df_vp.txt | tail -3; grep -q " 0 problems" /tmp/df_vp.txt || die "pin check failed"
grep -E 'DIE_AREA|CORE_AREA|CLOCK_PERIOD' "$PD/config.json"
echo "NEXT: FLOW.md step 1 (simulation)"
