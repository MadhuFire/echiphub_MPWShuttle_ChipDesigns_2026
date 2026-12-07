#!/bin/bash
# Builds the four files for the portal in ~/df_submission/<name>/ (a new folder; refuses to overwrite).
# Usage: bash scripts/30_make_submission.sh [DesignName] [ddmmyyyy] [version]
#   DesignName must be written exactly like the portal shows it, with spaces -> _ (default DirectFlash01).
. "$(dirname "$0")/env.sh"
DN=${1:-DirectFlash01}; DT=${2:-$(date +%d%m%Y)}; VER=${3:-v1}
RUN=$(cat $HOME/df_chip/LAST_RUN 2>/dev/null) || die "run scripts/20_assemble.sh first"
[ -s $RUN/$SN.gds ] && [ -s $RUN/$SN.cdl ] || die "no assembled chip in $RUN"
[ "$(grep -c '<item>' $RUN/${SN}_drc.lyrdb)" = 0 ] || die "full-chip DRC of $RUN is not 0: not submittable"
grep -q "Congratulations" $RUN/lvs_run.log || die "full-chip LVS of $RUN did not match: not submittable"
N=${SN}_${DN}_${DT}_${VER}; O=$HOME/df_submission/$N
[ -e "$O" ] && die "$O exists already (choose another version/date or move it)"
mkdir -p "$O" && cd "$O" && cp $RUN/$SN.gds $N.gds && cp $RUN/$SN.cdl $N.cdl
echo "=== DRC on the renamed file"
klayout -b -rd input=$N.gds -rd top_cell=$SN -rd report1=${N}_drc.lyrdb -r "$DRCDECK" > drc_final.log 2>&1
CNT=$(grep -c '<item>' ${N}_drc.lyrdb); echo "DRC items: $CNT"; [ "$CNT" = 0 ] || die "renamed file has DRC items"
{ echo "DRC report  : $N.gds"; echo "Deck        : cp8d_drc.drc  $(grep -m1 -E '^#/// +[0-9]+\.[0-9]+ ' "$DRCDECK" | sed 's/^#\/*  *//; s/ *\/*$//; s/  */ /g' | sed 's/^\([0-9.]*\) \([0-9\/]*\).*/version \1 (\2)/')"
  echo "Tool        : $(klayout -v 2>&1 | head -1)"; echo "Top cell    : $SN"; echo "Date        : $(date '+%Y-%m-%d %H:%M')"
  echo "Violations  : $CNT"; echo "Result      : CLEAN (0 violations)"; echo "Result DB   : ${N}_drc.lyrdb"; } > ${N}_drc.txt
md5sum $N.gds > ${N}_md5sum.txt
echo "=== top cell check"
klayout -b -r "$K/tools/check_top.py" -rd gds=$N.gds -rd top=$SN 2>&1 | tee top_check.log | grep -v "^$"
grep -q "TOP CHECK: OK" top_check.log || die "top cell / bbox check failed"
echo "=== files to upload"; ls -l "$O"; cat ${N}_md5sum.txt
python3 -c "import json,sys; g=json.load(open(sys.argv[1])); i=g['id_block']; print('ID block bottom-left for the form: %g , %g (um)    die size: %g x %g um' % (i['x'], i['y'], g['frame_size'], g['frame_size']))" "$K/chip/geometry.json"
cp -n "$O"/* "$HOME/Downloads/" 2>/dev/null && echo "copies are in ~/Downloads too"
