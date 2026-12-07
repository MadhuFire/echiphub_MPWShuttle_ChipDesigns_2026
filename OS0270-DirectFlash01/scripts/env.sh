# sourced by every script: finds the pack folder, OpenLane, the PDK. Edit nothing here.
K=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
OL=${OPENLANE_PATH:-/labroot/OpenLane}
[ -d "$OL/designs/project_scl_cp8d" ] || { echo "OpenLane not found at $OL (export OPENLANE_PATH=...)"; exit 1; }
# PD must be a directflash project. A leftover PD from another design in the same terminal (e.g. project_directflash) is IGNORED, never used.
case "${PD:-}" in *project_directflash*) ;; *) [ -n "${PD:-}" ] && echo "note: ignoring PD=$PD (not a directflash project)"; PD=$OL/designs/project_scl_cp8d/project_directflash ;; esac
: "${PDK_ROOT:?PDK_ROOT is not set: export PDK_ROOT=/home/echiphub/my_dtech_cp8d/Open_Source_SCL_0.8micron_PDK_digital/open_source_scl_cp8d/open_pdks}"
: "${PDK:=scl_cp8d}"
DRCDECK=$PDK_ROOT/$PDK/libs.tech/klayout/tech/drc/cp8d_drc.drc
LVSDECK=$PDK_ROOT/$PDK/libs.tech/klayout/tech/lvs/lvs_os_scl_cp8d.lvs
SN=OS0270
die(){ echo "STOP: $*"; exit 1; }
