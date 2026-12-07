# echiphub MPW Shuttle Chip Designs 2026

Four digital ASIC designs made by a team of two for the **NIELIT / SCL open-source MPW shuttle (2026)**, using the SCL 0.8 um (CP8D) and 1.2 um (C1D) processes. Each design has its own folder with the RTL, the flow scripts, the checked layout (GDS), and the DRC / LVS / simulation evidence.

> Status: all four layouts were submitted for fabrication in December 2026. They passed the SCL DRC deck with 0 violations. **No silicon has been measured yet**; timing numbers are pre-silicon estimates.

## The four designs

| Silicon no. | Design | What it is | Process | Die | Folder |
|---|---|---|---|---|---|
| OS0270 | **DirectFlash01** | UART-to-SPI-flash programmer: a PC talks over a USB-UART (CP2102) to the chip, which reads, programs and erases one of two W25Q128 (16 MiB) SPI NOR flashes | SCL 0.8 um CP8D | 5 x 5 mm | [`OS0270-DirectFlash01`](OS0270-DirectFlash01) |
| OS0331 | **Multi-stage Ring Oscillator** | three free-running ring oscillators (55 / 97 / 143 stages) with /16 and /1024 dividers, to measure the real gate delay of the process | SCL 0.8 um CP8D | 2 x 2 mm | [`OS0331-Multi-stage-Ring-Oscillator`](OS0331-Multi-stage-Ring-Oscillator) |
| OS0415 | **MiniCalc01** | 4-digit integer calculator: 18 direct keys (0-9, + - x /, sqrt, =, C, BS), 8-digit result on a MAX7219 display module | SCL 0.8 um CP8D | 5 x 5 mm | [`OS0415-MiniCalc01`](OS0415-MiniCalc01) |
| OS0516 | **Serial Parallel Converter ASIC** | 8-bit register that works as SIPO (serial in, parallel out) and PISO (parallel in, serial out), asynchronous clear, 10 MHz | SCL 1.2 um C1D | 3 x 3 mm | [`OS0516-Serial-Parallel-Converter-ASIC`](OS0516-Serial-Parallel-Converter-ASIC) |

## Submitted files and checksums

| Silicon no. | GDS file | md5 | DRC (SCL deck) | Other checks |
|---|---|---|---|---|
| OS0270 | `OS0270_DirectFlash01_05122026_v1.gds` | `99671a2e094ee787b7691a26f0022687` | 0 violations | LVS match; STA (typical corner) WNS 0.00, TNS 0.00 |
| OS0331 | `OS0331_Multi-stage_Ring_Oscillator_02122026_v1.gds` | `71294f017a6c61b0108bb5012e5adedb` | 0 violations | delay-model simulation 14/14 (no STA: the ring has no clock) |
| OS0415 | `OS0415_MiniCalc01_04122026_v1.gds` | `e862ccab4c6cc2d3d9a4469f0f24669f` | 0 violations | LVS match; post-layout timing not verified |
| OS0516 | `OS0516_Serial_Parallel_Converter_ASIC_05122026_v1.gds` | `512cc7f29dd4cfc1af0c587966fb7de2` | 0 violations | LVS match; gate-level simulation 4105 checks, 0 errors; STA with assumed constraints, positive slack |

Check a file after downloading it: `md5sum <file>.gds` (Linux / Git Bash) or `certutil -hashfile <file>.gds MD5` (Windows) must print the number above.

## Repository layout

```
echiphub_MPWShuttle_ChipDesigns_2026/
├── README.md                                  this page
├── OS0270-DirectFlash01/
├── OS0331-Multi-stage-Ring-Oscillator/
├── OS0415-MiniCalc01/
└── OS0516-Serial-Parallel-Converter-ASIC/
```

Every design folder has its own `README.md` (start there). The inside of each folder differs a little because each pack was made at a different time, but all of them contain the submitted GDS with its DRC report and md5 file, the RTL, the flow scripts and the reports.

## Tools

OpenLane 1.0.2 (OpenROAD, Yosys) in the ChipCraft VM, KLayout 0.30.x (DRC and LVS with the SCL rule decks), Icarus Verilog, OpenSTA. Placement and routing of OS0516 are done by a KLayout (Python) script instead of OpenLane.

## Not included

- The SCL PDK itself (rule decks, libraries, technology files): get it from SCL. Some folders contain the unmodified SCL pad frame, ID block and a few library or LEF files that the flow needs. They belong to SCL and keep SCL's licence.
- Results from silicon. This repository will be updated when chips come back and are measured.

## License

Apache License 2.0, see [`LICENSE`](LICENSE). [`NOTICE`](NOTICE) lists the files that are not ours (SCL frames, ID blocks, library and LEF files) and are not covered.

## Team

| Name | GitHub | Role |
|---|---|---|
| `<Your name>` | `@<your-username>` | `<e.g. design, layout, verification>` |
| `<Friend's name>` | `@<friend-username>` | `<e.g. RTL, simulation, documentation>` |

Both team members work on this repository. The silicon-number blocks (OS0270, OS0331, OS0415, OS0516) were issued by NIELIT.
