#!/usr/bin/env bash
#
# Build the capwap-wtp OpenWrt IPK using the OpenWrt SDK in Docker.
#
# The package definition in wtp/Makefile is used for packaging, but the source
# is taken from a local capwap-wtp checkout (mounted read-only) rather than a
# remote git URL, so the resulting IPK always reflects the current working tree
# of that checkout.
#
# Usage:
#   ./build-ipk.sh [sdk-image]
#
#   sdk-image  OpenWrt SDK image (default: openwrt/sdk:x86-64-23.05.5)
#
# The capwap-wtp source is cloned from its git tag (defined in wtp/Makefile) by
# the OpenWrt download step inside the SDK container. The SDK container is kept
# alive between runs with caches under ./.cache/, so subsequent invocations reuse
# the toolchain/prepared feeds and do a fast incremental build.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_IMAGE="${1:-openwrt/sdk:x86-64-23.05.5}"
IMAGE_TAG="${SDK_IMAGE##*:}"
CONTAINER_NAME="wtp-ipk-build-${IMAGE_TAG//[:/]/-}"

CACHE_DIR="${SCRIPT_DIR}/.cache/${IMAGE_TAG}"
OUT_DIR="${SCRIPT_DIR}/bin"
SRC_PKG_DIR="${SCRIPT_DIR}/wtp"
PKG_DIR="${CACHE_DIR}/package/capwap-wtp"

# Persist build outputs (IPK) and caches across container lifecycles.
mkdir -p "${OUT_DIR}" "${CACHE_DIR}/dl" "${CACHE_DIR}/feeds"

# Assemble the package directory: committed source Makefile + the feed's
# init/config files. The Makefile is re-synced from wtp/ on every run so
# wtp/Makefile stays the single source of truth; the files/ dir is only created
# when missing so the live bind-mount is never recreated under a running
# container (which would break the mount for subsequent incremental runs).
if [ ! -d "${PKG_DIR}/files" ]; then
  mkdir -p "${PKG_DIR}/files"
fi
cp "${SRC_PKG_DIR}/Makefile" "${PKG_DIR}/Makefile"
[ -f "${PKG_DIR}/files/capwap-wtp.init" ]   || cp "${SCRIPT_DIR}/wtp/files/capwap-wtp.init"   "${PKG_DIR}/files/"
[ -f "${PKG_DIR}/files/capwap-wtp.config" ] || cp "${SCRIPT_DIR}/wtp/files/capwap-wtp.config" "${PKG_DIR}/files/"

# ---------------------------------------------------------------------------
# Container management. A container's /builder/feeds bind mount can go "dangling"
# if its host source dir is removed/recreated while the container is up (the
# mount then points at a deleted inode: every op returns ENOENT, so the build's
# prepare-tmpinfo `ln feeds/base` fails). Detect that and force a fresh recreate.
CONTAINER_EXISTS="$(docker ps -a --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}" && echo 1 || echo 0)"
if [ "${CONTAINER_EXISTS}" -eq 1 ] && ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
  docker start "${CONTAINER_NAME}" >/dev/null
fi
if [ "${CONTAINER_EXISTS}" -eq 1 ]; then
  # Probe the mounted feeds dir for writability; a broken (dangling) mount
  # fails every syscall with ENOENT.
  if ! docker exec "${CONTAINER_NAME}" bash -c 'touch "/builder/feeds/.probe" 2>/dev/null && rm -f "/builder/feeds/.probe"' 2>/dev/null; then
    echo "==> Broken /builder/feeds mount detected; recreating container..."
    docker rm -f "${CONTAINER_NAME}" >/dev/null
    CONTAINER_EXISTS=0
  fi
fi

if [ "${CONTAINER_EXISTS}" -eq 0 ]; then
  echo "==> Creating SDK container (${CONTAINER_NAME})..."
  docker run -d \
    --name "${CONTAINER_NAME}" \
    --user "$(id -u):$(id -g)" \
    --network host \
    -v "${PKG_DIR}:/builder/package/capwap-wtp:ro" \
    -v "${OUT_DIR}:/out" \
    -v "${CACHE_DIR}/dl:/builder/dl" \
    -v "${CACHE_DIR}/feeds:/builder/feeds" \
    "${SDK_IMAGE}" \
    sleep infinity >/dev/null

  echo "==> First-time setup (runs once)..."
  docker exec "${CONTAINER_NAME}" bash -c '
    set -euo pipefail
    [ -f feeds.conf ] || cp feeds.conf.default feeds.conf
    # Update the base and packages feeds. libuci/libubox/libiwinfo/libopenssl
    # and libpcap (all capwap-wtp deps) are provided by the "packages" feed.
    ./scripts/feeds update base packages
    ./scripts/feeds install -p packages libpcap libuci libubox libiwinfo libopenssl
    cat <<EOF > .config
CONFIG_ALL_NONSHARED=n
CONFIG_ALL_KMODS=n
CONFIG_ALL=n
CONFIG_PACKAGE_capwap-wtp=m
EOF
    make defconfig
  '
else
  docker start "${CONTAINER_NAME}" >/dev/null 2>&1 || true
  echo "==> Reusing SDK container (${CONTAINER_NAME})..."
fi

# Ensure the packages feed (source of libpcap/libuci/libubox/libiwinfo/
# libopenssl) is installed even on a reused container that predates feed setup.
# Idempotent: no-ops once the feed is present.
docker exec "${CONTAINER_NAME}" bash -c '
  set -euo pipefail
  [ -f feeds.conf ] || cp feeds.conf.default feeds.conf
  if [ ! -d feeds/packages ]; then
    ./scripts/feeds update packages >/dev/null
    ./scripts/feeds install -p packages libpcap libuci libubox libiwinfo libopenssl >/dev/null
  fi
'

echo "==> Building capwap-wtp..."
docker exec "${CONTAINER_NAME}" bash -c '
  set -euo pipefail
  # Guard against the package being disabled in .config (e.g. after a config
  # regeneration), then rebuild.
  if ! grep -q "^CONFIG_PACKAGE_capwap-wtp=m" .config; then
    echo "CONFIG_PACKAGE_capwap-wtp=m" >> .config
    make defconfig >/dev/null
  fi
  # prepare-tmpinfo (which (re)creates the shared feeds/base link) is racy under
  # parallel make, so settle it serially first, then parallel-compile.
  make -j1 prepare-tmpinfo >/dev/null
  # Build & install the capwap-wtp dependency libraries into the target staging
  # dir first: their headers (.h) and libs must be present under
  # $(STAGING_DIR)/usr for capwap-wtp Build/Compile to succeed. These come from
  # the "packages" feed (see first-time setup), and OpenWrt also builds them
  # automatically as DEPENDS, but we stage them explicitly for determinism.
  for lib in libpcap libuci libubox libiwinfo libopenssl; do
    make -j$(nproc) "package/$lib/compile" >/dev/null
    make -j$(nproc) "package/$lib/install" >/dev/null
  done
  # Verify libpcap headers actually reached the staging dir; fail loudly if not.
  if ! ls staging_dir/target-*/usr/include/pcap.h >/dev/null 2>&1; then
    echo "error: libpcap staging headers not found (pcap.h missing)" >&2
    exit 1
  fi
  make -j$(nproc) package/capwap-wtp/compile V=s
'

echo "==> Copying IPK out..."
docker exec "${CONTAINER_NAME}" bash -c '
  rm -f /out/capwap-wtp*.ipk
  find bin/packages -name "capwap-wtp*.ipk" -exec cp -v {} /out/ \;
'

echo "==> Done (IPK in ${SCRIPT_DIR}/bin):"
ls -lh "${OUT_DIR}"