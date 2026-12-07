#!/bin/bash
# Step 4 helper: first writes the router blockage file (metal1 over the cell bodies, PDK rule 9.4.1), then runs detailed routing in a DETACHED docker container (name: dfroute), so a desktop crash or a closed terminal does NOT kill it.
# Live log: $PD/routing_live.log.   Usage: bash scripts/run_route.sh        (after FLOW.md step 3; needs the same exports as step 0)
. "$(dirname "$0")/env.sh"
[ -f "$PD/runs/RUN/results/cts/directflash_plcts.def" ] || die "no placed+CTS DEF: finish FLOW.md step 3 first"
[ -s "$PDK_ROOT/$PDK/libs.ref/digital_cp8d/lef/core_cp8d.lef" ] || die "PDK core LEF not found (PDK_ROOT wrong?)"
python3 "$K/tools/gen_body_obs.py" "$PD/runs/RUN/results/cts/directflash_plcts.def" "$PDK_ROOT/$PDK/libs.ref/digital_cp8d/lef/core_cp8d.lef" "$PD/3_src/body_obs.txt" || die "gen_body_obs failed"
docker ps -a --format '{{.Names}}' | grep -qx dfroute && die "container dfroute exists (docker ps -a). Running: wait for it. Finished: check routing_live.log, then docker rm dfroute"
[ -e "$PD/routing_live.log" ] && mv "$PD/routing_live.log" "$PD/routing_live_$(date +%d%m_%H%M%S).log"
docker run --rm -d --name dfroute -v "$OL":/openlane -v "$OL/designs":/openlane/install -v "$HOME":"$HOME" -v "$PDK_ROOT":"$PDK_ROOT" \
  -e PDK_ROOT="$PDK_ROOT" -e PDK="$PDK" --user "$(id -u):$(id -g)" --network host --security-opt seccomp=unconfined \
  ghcr.io/the-openroad-project/openlane:ff5509f65b17bfa4068d5336495ab1718987ff69-amd64 \
  bash -c 'export DESIGN_DIR=/openlane/designs/project_scl_cp8d/project_directflash DESIGN_NAME=directflash; openroad -exit $DESIGN_DIR/3_src/routing_nopoly_adnr_cp8d.tcl > $DESIGN_DIR/routing_live.log 2>&1' >/dev/null || die "docker run failed"
sleep 3; docker ps --filter name=dfroute --format 'running: {{.Names}} {{.Status}}'
echo 'watch:  grep -E "Start [0-9]+(st|nd|rd|th) optimization|Number of violations" $PD/routing_live.log | tail -4'
echo 'done when:  docker ps shows nothing  and  ls $PD/runs/RUN/results/routing/drc.rpt'
