#!/usr/bin/env bash
# Host-side orchestration for building the Frame bitstream with Radiant in an
# x86-64 container. Run from anywhere; paths are resolved relative to this file.
#
#   ./run.sh build-image                         # build the Docker image (once)
#   ./run.sh install /path/to/Radiant-2023.2-Linux.bin   # install Radiant (once)
#   ./run.sh bitstream /path/to/license.dat      # build the bitstream
#   ./run.sh shell                               # interactive debug shell
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${HERE}/../../.." && pwd)"   # docker-radiant -> source/fpga/.. -> repo root
# (docker-radiant lives at <repo>/docker-radiant, so:)
REPO_ROOT="$(cd "${HERE}/.." && pwd)"

IMAGE="frame-radiant:latest"
VOLUME="frame-radiant-install"     # persists /opt/lscc across runs
# Fixed MAC so your node-locked Radiant license stays valid across runs.
MAC="02:42:ac:13:37:01"

PLATFORM="--platform=linux/amd64"
IT="$([ -t 1 ] && echo "-it" || echo "")"

case "${1:-}" in
  build-image)
    docker build ${PLATFORM} -t "${IMAGE}" "${HERE}"
    docker volume create "${VOLUME}" >/dev/null
    echo "Image built. Container MAC will be pinned to ${MAC} -- license it to that."
    ;;

  install)
    INSTALLER="${2:?usage: run.sh install /path/to/Radiant-<ver>-Linux.bin}"
    INSTALLER_ABS="$(cd "$(dirname "$INSTALLER")" && pwd)/$(basename "$INSTALLER")"
    docker run --rm $IT ${PLATFORM} --mac-address "${MAC}" \
        -v "${VOLUME}:/opt/lscc" \
        -v "$(dirname "$INSTALLER_ABS"):/installer:ro" \
        "${IMAGE}" \
        install-radiant.sh "/installer/$(basename "$INSTALLER_ABS")"
    ;;

  bitstream)
    LICENSE="${2:?usage: run.sh bitstream /path/to/license.dat}"
    LICENSE_ABS="$(cd "$(dirname "$LICENSE")" && pwd)/$(basename "$LICENSE")"
    docker run --rm $IT ${PLATFORM} --mac-address "${MAC}" \
        -v "${VOLUME}:/opt/lscc" \
        -v "${REPO_ROOT}:/repo" \
        -v "${LICENSE_ABS}:/work/license.dat:ro" \
        "${IMAGE}" \
        build.sh
    echo "If it succeeded, ${REPO_ROOT}/source/fpga/fpga_application.h is updated."
    ;;

  shell)
    docker run --rm $IT ${PLATFORM} --mac-address "${MAC}" \
        -v "${VOLUME}:/opt/lscc" \
        -v "${REPO_ROOT}:/repo" \
        "${IMAGE}" /bin/bash
    ;;

  *)
    grep '^#' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
