#!/bin/sh
# Rebuild the single-file RTL used by the SCL/OpenLane scripts from the master files in rtl/. ALWAYS edit rtl/, never 1_RTL/.
rm -f openlane/project_directflash/1_RTL/*.v
python3 tools/make_single_rtl.py
