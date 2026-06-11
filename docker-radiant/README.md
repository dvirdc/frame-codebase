# Building the Frame FPGA bitstream (with the polygon-engine fix) via Radiant

The Frame design depends on Lattice proprietary IP (MIPI CSI-2 receiver, PLL),
so the bitstream can only be built with **Lattice Radiant**. Radiant is
Windows/Linux-only, so on an Apple-Silicon Mac we run it in an **emulated
x86-64 Linux container**. It works, but place-and-route under emulation is slow
(expect tens of minutes).

This directory contains everything except the two things Lattice puts behind a
login, which **you** must provide: the Radiant installer and a license file.

## What's already done
- `source/fpga/modules/graphics/polygon_engine.sv` — bug-fixed, sim-verified.
- `source/fpga/modules/graphics/polygon_spi_decoder.sv` — new, sim-verified.
- `source/fpga/modules/graphics/graphics.sv` — wired to use them.
- `source/fpga/radiant/frame.rdf` — **both new files added to the project**
  (they were never in the Radiant build before).

## Prerequisites you must supply
1. **Docker Desktop** running (it is, and amd64 emulation is enabled).
2. **Radiant 2023.2 for Linux** — download from
   <https://www.latticesemi.com/latticeradiant> (free Lattice account). You want
   the Linux installer, e.g. `Radiant-2023.2-Linux.bin`. Match the version in
   `frame.rdf` (`radiant="2023.2..."`); if you use a different version, set
   `RADIANT_VERSION` in the Dockerfile/scripts to match.
3. **A node-locked license** for the container's pinned MAC `02:42:ac:13:37:01`:
   - On the Lattice licensing portal, request a free Radiant license using that
     MAC as the NIC/host id.
   - Save the resulting `license.dat`.

## Steps
```bash
cd docker-radiant

# 1) Build the container image (once). Pins the licensing MAC.
./run.sh build-image

# 2) Install Radiant into a persistent volume (once). Slow; ~5 GB.
./run.sh install /path/to/Radiant-2023.2-Linux.bin

# 3) Build the bitstream. Produces source/fpga/fpga_application.h.
./run.sh bitstream /path/to/license.dat
```

A successful run regenerates `source/fpga/fpga_application.h` (the LZ4-compressed
bitstream blob, embedded into firmware).

## After the bitstream builds
The new FPGA image is just a C array in `fpga_application.h`. To get it onto the
glasses:
```bash
# back on the Mac, build the firmware that embeds the new bitstream:
cd source/application && make            # reuses the updated fpga_application.h
# then package + BLE-DFU it (see source/bootloader + the repo's release target).
```
Then drive the hardware polygon engine from Lua with
`frame.fpga_write(0x15, <vertex bytes>)` + `frame.display.show()` (or add a
`frame.display.polygon()` firmware binding). **Do the DFU only with the battery
healthy / on charge** — a power loss mid-flash can brick the device, and you're
on BLE-DFU-only.

## Troubleshooting
- **`radiantc` not found after install** — the installer used a different path
  or version. Run `./run.sh shell`, find it under `/opt/lscc/...`, and set
  `RADIANT_VERSION` (and `RADIANT_BIN`) accordingly.
- **License/`FLEXlm` errors** — confirm the license MAC matches `02:42:ac:13:37:01`
  (printed by `build.sh`), and that `LM_LICENSE_FILE` points at your `license.dat`.
- **Missing X/font libs at launch** — add the package to the Dockerfile's
  `apt-get install` list (Radiant's release notes list required Linux packages).
- **Unattended install fails** — `./run.sh shell`, then run the `.bin` installer
  manually in `--mode text`, installing to `/opt/lscc/radiant/2023.2`.
