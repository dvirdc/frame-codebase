#!/usr/bin/env bash
# Build the Frame FPGA bitstream (with the polygon-engine fix) via Radiant,
# then package it into source/fpga/fpga_application.h. Run inside the container.
# Version-agnostic: auto-detects whichever Radiant is installed.
set -euo pipefail

# Auto-detect Radiant by locating radiantc itself (there are many bin/lin64
# dirs; only the top-level one has radiantc).
RADIANTC_PATH="$(find /opt/lscc -type f -name radiantc -path '*/bin/lin64/radiantc' 2>/dev/null | head -1)"
RADIANT_BIN="$([ -n "${RADIANTC_PATH}" ] && dirname "${RADIANTC_PATH}" || true)"
export PATH="${RADIANT_BIN}:${PATH}"

# Node-locked license (tied to the container's pinned MAC). The host run script
# mounts your license file to /work/license.dat.
export LM_LICENSE_FILE="${LM_LICENSE_FILE:-/work/license.dat}"

if [ -z "${RADIANT_BIN}" ] || [ ! -x "${RADIANT_BIN}/radiantc" ]; then
    echo "ERROR: Radiant not installed. Run './run.sh install <installer>' first." >&2
    exit 1
fi
if [ ! -f "${LM_LICENSE_FILE}" ]; then
    echo "ERROR: license file not found at ${LM_LICENSE_FILE}." >&2
    exit 1
fi

MAC="$(cat /sys/class/net/eth0/address 2>/dev/null || echo '?')"
echo "Radiant : $(${RADIANT_BIN}/radiantc --version 2>&1 | head -1 || true)"
echo "Radiant dir: ${RADIANT_BIN}"
echo "License : ${LM_LICENSE_FILE}   (container MAC: ${MAC})"
echo ""

cd /repo/source/fpga
echo "=== Radiant PAR + Export (slow under x86 emulation; be patient) ==="
# The Export step runs Qt tools (tmcheck) that need the xcb platform plugin,
# i.e. a display. Start an explicit Xvfb and export DISPLAY so it is reliably
# inherited all the way down to radiantc's sub-tools (xvfb-run's DISPLAY didn't
# propagate through the radiantc process tree).
# -ac disables X access control so tmcheck can connect without an xauth cookie
# (the failure was an auth/connection issue, not missing plugin libs).
Xvfb :99 -screen 0 1280x1024x24 -ac -nolisten tcp >/tmp/xvfb.log 2>&1 &
XVFB_PID=$!
export DISPLAY=:99
export QT_QPA_PLATFORM=xcb
sleep 3
make radiant RADIANT_PATH="${RADIANT_BIN}"
MK_RC=$?
kill "${XVFB_PID}" 2>/dev/null || true
[ "${MK_RC}" -ne 0 ] && exit "${MK_RC}"

echo ""
echo "=== Build complete. Updated bitstream blob: ==="
ls -l /repo/source/fpga/fpga_application.h
