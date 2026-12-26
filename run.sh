#!/usr/bin/env bash
#
# Install and run the capwap-wtp IPK in a local OpenWrt container.
#
# This reuses the OpenWrt SDK container that build-ipk.sh creates and treats its
# target staging rootfs (staging_dir/target-*_musl/root-*) as a local, runnable
# OpenWrt userland. It extracts the built .ipk into that rootfs, then runs the
# WTP daemon (via the musl loader) as init(8)/procd would.
#
# Usage:
#   ./run.sh [sdk-image]
#
#   sdk-image  Same SDK image used by build-ipk.sh (default
#              openwrt/sdk:x86-64-23.05.5) so the reused container matches.
#
# Run with `--background` to launch the daemon in the background instead of
# streaming its logs to this terminal:
#   ./run.sh --background
#
# Run with `--down` to stop a background daemon:
#   ./run.sh --down
#
# The daemon is configured via environment variables (see src/main.c), a subset
# of which are mapped from the UCI config in the installed /etc/config file by
# the init script. Any CW_* variable may also be overridden directly, e.g.:
#   CW_WTP_NAME=WTP-AP-02 CW_SRC_CTRL=5246 ./run.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Parse args: --background and --down are flags; any other positional arg is
# the SDK image.
BACKGROUND=0
DOWN=0
POS_ARGS=()
for a in "$@"; do
  case "$a" in
    --background) BACKGROUND=1 ;;
    --down)       DOWN=1 ;;
    *) POS_ARGS+=("$a") ;;
  esac
done
SDK_IMAGE="${POS_ARGS[0]:-openwrt/sdk:x86-64-23.05.5}"

IMAGE_TAG="${SDK_IMAGE##*:}"
CONTAINER_NAME="wtp-ipk-build-${IMAGE_TAG//[:/]/-}"

# --down: stop a background WTP daemon running in the container.
if [ "${DOWN}" -eq 1 ]; then
  if ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
    echo "==> SDK container ${CONTAINER_NAME} not running; nothing to stop."
    exit 0
  fi
  echo "==> Stopping containerized capwap-wtp..."
  # Match the daemon by its resolved binary path (the musl loader execs
  # <rootfs>/usr/sbin/capwap-wtp), not the wrapping bash scan itself.
  docker exec "${CONTAINER_NAME}" bash -c '
    for p in /proc/[0-9]*; do
      exe=$(readlink "$p/exe" 2>/dev/null) || continue
      case "$exe" in
        */usr/sbin/capwap-wtp|*/capwap-wtp) kill "${p##*/}" 2>/dev/null && echo "stopped ${p##*/}";;
      esac
    done
  ' >/dev/null 2>&1 || true
  echo "==> capwap-wtp stopped."
  exit 0
fi
IPK="$(ls "${SCRIPT_DIR}"/bin/capwap-wtp_*.ipk 2>/dev/null | tail -1 || true)"

if [ -z "${IPK}" ]; then
  echo "error: no built IPK in ${SCRIPT_DIR}/bin (run ./build-ipk.sh first)" >&2
  exit 1
fi

if ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
  echo "error: SDK container ${CONTAINER_NAME} not running (run ./build-ipk.sh first)" >&2
  exit 1
fi

# Install/copy the built IPK into the container and extract it into the OpenWrt
# target rootfs so the binary, config and init script are present.
docker cp "${IPK}" "${CONTAINER_NAME}:/tmp/capwap-wtp.ipk" >/dev/null
# Install the inner runner helper.
docker cp "${SCRIPT_DIR}/run/run-capwap-wtp.sh" "${CONTAINER_NAME}:/builder/run-capwap-wtp.sh" >/dev/null

ROOTFS="$(
  docker exec "${CONTAINER_NAME}" bash -c '
    set -euo pipefail
    ROOT=$(ls -d staging_dir/target-*_musl/root-* 2>/dev/null | head -1)
    [ -n "$ROOT" ] || { echo "error: no OpenWrt target rootfs; run ./build-ipk.sh" >&2; exit 1; }
    ARCH=$(echo "$ROOT" | sed -E "s#staging_dir/target-(.*)_musl/root-.*#\1#")
    # Extract the freshly copied .ipk (matches ../bin) into the rootfs: the data
    # payload carries the binary + config + init script.
    rm -rf /tmp/ipkx
    mkdir -p /tmp/ipkx
    tar -xzf /tmp/capwap-wtp.ipk -C /tmp/ipkx
    tar -xzf /tmp/ipkx/data.tar.gz -C "$ROOT"
    chmod +x /builder/run-capwap-wtp.sh
    echo "$ARCH"
  '
)"

echo "==> Installed capwap-wtp into OpenWrt rootfs (arch: ${ROOTFS})"

# Resolve the daemon config to env vars the binary understands.
ac_address="$(awk -F"'" '/option ac_address/{gsub(/[ \t]/,"",$2); print $2; exit}' "${SCRIPT_DIR}/wtp/files/capwap-wtp.config")"
ac_address="${ac_address:-127.0.0.1}"
interface="$(awk -F"'" '/option interface/{gsub(/[ \t]/,"",$2); print $2; exit}' "${SCRIPT_DIR}/wtp/files/capwap-wtp.config")"
interface="${interface:-}"

export CW_AC_IP="${CW_AC_IP:-${ac_address}}"
[ -n "${interface}" ] && export CW_WTP_TAP="${CW_WTP_TAP:-${interface}}"

# Build the -e flag list for the env vars to export into the container.
E_FLAGS=()
[ -n "${CW_AC_PORT:-}" ] && E_FLAGS+=(-e "CW_AC_PORT=${CW_AC_PORT}")
[ -n "${CW_SRC_CTRL:-}" ] && E_FLAGS+=(-e "CW_SRC_CTRL=${CW_SRC_CTRL}")
[ -n "${CW_SRC_DATA:-}" ] && E_FLAGS+=(-e "CW_SRC_DATA=${CW_SRC_DATA}")
[ -n "${CW_WTP_NAME:-}" ]  && E_FLAGS+=(-e "CW_WTP_NAME=${CW_WTP_NAME}")
[ -n "${CW_WTP_ID:-}" ]    && E_FLAGS+=(-e "CW_WTP_ID=${CW_WTP_ID}")
[ -n "${CW_WTP_TAP:-}" ]   && E_FLAGS+=(-e "CW_WTP_TAP=${CW_WTP_TAP}")

echo "==> Starting capwap-wtp (AC=${CW_AC_IP}, tap=${CW_WTP_TAP:-synthetic})..."
if [ "${BACKGROUND}" -eq 1 ]; then
  # Launch in the container background; logs go back to the container.
  docker exec -d \
    -e "CW_AC_IP=${CW_AC_IP}" \
    "${E_FLAGS[@]}" \
    "${CONTAINER_NAME}" \
    /builder/run-capwap-wtp.sh
  echo "==> capwap-wtp running in the background (AC=${CW_AC_IP}); attach with:"
  echo "    docker attach ${CONTAINER_NAME} || docker exec ${CONTAINER_NAME} ps"
else
  # Stream the daemon's stdout/stderr to this terminal (foreground as procd
  # would). -t is used only when this is a real TTY.
  TTY_FLAG=()
  [ -t 1 ] && TTY_FLAG=(-t)
  docker exec "${TTY_FLAG[@]}" \
    -e "CW_AC_IP=${CW_AC_IP}" \
    "${E_FLAGS[@]}" \
    "${CONTAINER_NAME}" \
    /builder/run-capwap-wtp.sh
fi