# OS0270 - DirectFlash01 (SCL 0.8 um CP8D, 5 mm x 5 mm, 5 V, 12 MHz)

A UART-to-SPI-flash bridge on a chip. A PC (through a CP2102 USB-UART) sends packets at a fixed 115200 baud; the chip decodes them with one small state machine (no CPU) and reads, programs or erases one of two W25Q128 (16 MiB) SPI NOR flashes, one active at a time. The slot is chosen by protocol command 0x14.

| Item | Value |
|---|---|
| Top cell | `OS0270`, 5000 x 5000 um (SCL `frame5mmx5mm`) |
| Core | `directflash_core`, about 3,410 cells, clock 12 MHz (external crystal oscillator) |
| Signals | 17: in `clk rst_n uart_rx f1_do f2_do`; out `uart_tx f1_clk f1_cs_n f1_di f2_clk f2_cs_n f2_di led_known led_busy led_rx slot_led[1:0]` |
| Commands | GET_INFO 0x01, JEDEC 0x02, STATUS 0x03, ERASE_SECTOR 0x10, WRITE 0x11, READ 0x12, ERASE_BLOCK 0x13, SELECT_SLOT 0x14, RESET 0x7F |
| Submitted GDS | `df_submission/OS0270_DirectFlash01_05122026_v1/OS0270_DirectFlash01_05122026_v1.gds` |
| GDS md5 | `99671a2e094ee787b7691a26f0022687` |
| DRC | SCL `cp8d_drc.drc` v1.1, KLayout 0.30.5: 0 violations |
| LVS | netlists match |
| STA | after a timing ECO, typical corner: WNS 0.00, TNS 0.00 (`project_directflash/eco_timing_q2/sta/`) |

## Folders

| Folder | Content |
|---|---|
| `df_submission/` | the files uploaded to the portal: GDS, CDL, DRC report (`_drc.txt`, `_drc.lyrdb`), md5, top-cell check |
| `df_chip/` | chip assembly run: frame, ID block, core GDS, full-chip LVS database, logs |
| `project_directflash/` | the OpenLane project: `1_RTL/` (RTL), `3_src/` (flow scripts), `runs/RUN/` (synthesis, placement, CTS, routing, reports), `5_klayout/` (core GDS, CDL, DRC and LVS), `eco_timing_q2/` (final routing, SPEF, STA), testbenches in `2_iverilog_prelayout/`, `4B_...`, `6_iverilog_postlayout/` |
| `scripts/`, `tools/` | the flow steps and the checks and generators |
| `README_FINAL.txt` | the short status note written when the files were frozen |

Read `README_FINAL.txt` first, then `project_directflash/1_RTL/directflash.v` (its header explains the design).

## Layout pictures (KLayout 0.30.5)

![Full chip](images/OS0270_DirectFlash01_layout_full_chip.png)

Full chip: pad ring with the core in the middle.

![Zoom on the top-left corner](images/OS0270_DirectFlash01_layout_zoom_pad_and_ID_block.png)

Top-left corner: pads and the silicon-number block `OS0270`.

## Notes

- Size: about 90 MB. The biggest files are intermediate results (`project_directflash/3_src/body_obs.txt`, `eco_timing_q2/eco_obs.txt`, the `.odb` databases).
- Left out on purpose: older core versions (`5_klayout/lvs_drc/old_*`) and compiled simulation files (`*.vvp`). They are not the submitted design and can be made again.
- STA was reported for the typical corner only. Not verified: real silicon.
