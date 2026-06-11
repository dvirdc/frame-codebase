#!/usr/bin/env bash
# One-time Radiant install into /opt/lscc (a persistent named volume).
# Adaptive + non-interactive:
#   * modern QtIFW (4.x, e.g. Radiant 2025.x) -> headless `install --root ...`
#     (no display needed; cleanest under emulation)
#   * legacy QtIFW (2.x, e.g. Radiant 2023.2) -> control script under Xvfb
# Usage (inside the container):  install-radiant.sh /installer/<Radiant-installer>
set -euo pipefail

INSTALLER="${1:?usage: install-radiant.sh /path/to/Radiant installer (.run/.bin)}"
PREFIX=/opt/lscc/radiant

find_radiant() {
    local f
    f="$(find /opt/lscc -type f -name radiantc -path '*/bin/lin64/radiantc' 2>/dev/null | head -1)"
    # Must return 0 even when not found, or `set -e` kills the caller's
    # `EXISTING="$(find_radiant)"` assignment (silent instant exit).
    [ -n "${f}" ] && dirname "${f}" || true
}

EXISTING="$(find_radiant)"
if [ -n "${EXISTING}" ] && [ -x "${EXISTING}/radiantc" ]; then
    echo "Radiant already installed at ${EXISTING} -- skipping."
    exit 0
fi

echo "Probing installer options (Qt 'minimal' platform so --help can't crash)..."
HELP="$(QT_QPA_PLATFORM=minimal "${INSTALLER}" --help 2>&1 || true)"
echo "${HELP}" | grep -iE "accept-licenses|--root|--default-answer|--script|--console" || true

run_modern() {
    # QtIFW 4.x: fully headless CLI install (no GUI/display).
    for sub in install in; do
        echo ">> modern: ${sub} --root ${PREFIX} --accept-licenses --default-answer ..."
        set +e
        timeout 5400 env QT_QPA_PLATFORM=minimal "${INSTALLER}" "${sub}" \
            --root "${PREFIX}" \
            --accept-licenses --accept-messages --confirm-command --default-answer 2>&1 \
            | grep -iE "install|component|complete|finish|error|warning|fail" | tail -40
        set -e
        [ -n "$(find_radiant)" ] && return 0
    done
    return 1
}

run_legacy() {
    # QtIFW 2.x: its xcb GUI init SIGFPEs under emulation, but the built-in
    # --console text installer works headlessly. It needs --prefix, and we feed
    # 'y' to stdin to auto-accept the license / confirm prompts.
    local ver dir tmp
    ver="$(basename "${INSTALLER}" | grep -oE '^[0-9]+\.[0-9]+' | head -1)"
    dir="${PREFIX}/${ver:-current}"
    # The installer can't resolve /tmp on the overlay (reports 0 bytes free), so
    # point TMPDIR at the install volume, which it stats correctly (51GB free).
    tmp="/opt/lscc/_installtmp"; mkdir -p "${tmp}"
    echo ">> legacy: --console --prefix ${dir} (TMPDIR=${tmp}, auto-answer via 'yes')"
    set +e
    yes | timeout 5400 env QT_QPA_PLATFORM=minimal \
        TMPDIR="${tmp}" TMP="${tmp}" TEMP="${tmp}" "${INSTALLER}" \
        --console --prefix "${dir}" -v 2>&1 \
        | grep -iE "Installing|Copying|Creating|component|complete|finish|accept|license|agreement|error|exception|directory|space" \
        | tail -60
    set -e
    [ -n "$(find_radiant)" ]
}

if echo "${HELP}" | grep -qiE "accept-licenses|--default-answer|--root"; then
    echo "Detected MODERN QtIFW (headless capable)."
    run_modern || true
else
    echo "Detected LEGACY QtIFW (needs control script + display)."
    run_legacy || true
fi

BIN="$(find_radiant)"
if [ -z "${BIN}" ] || [ ! -x "${BIN}/radiantc" ]; then
    echo "ERROR: radiantc not found under /opt/lscc after install." >&2
    echo "Installer --help was:" >&2; echo "${HELP}" | head -40 >&2
    echo "Installed tree:" >&2; find /opt/lscc -maxdepth 4 2>/dev/null | head -60 >&2
    exit 1
fi
echo "Radiant installed OK: ${BIN}/radiantc"
"${BIN}/radiantc" --version 2>&1 | head -1 || true
