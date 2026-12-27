#!/usr/bin/env bash
#
# Build the capwap-wtp OpenWrt IPK using the official OpenWrt SDK tarball.
#
# The stripped openwrt/sdk *Docker* image doesn't ship the core library deps
# capwap-wtp needs (libuci, libubox, libopenssl, libiwinfo, libpcap), so this
# downloads the complete OpenWrt SDK tarball and builds directly in it. The SDK
# provides the prebuilt x86_64 musl toolchain and brings the dependency packages
# in via its feeds (base -> package/), so their headers/libs get staged for the
# build.
#
# Usage:
#   ./build-ipk.sh [sdk-url]
#
#   sdk-url  URL of the OpenWrt SDK tarball to use (default: the official
#            25.12.0 x86_64 musl SDK on downloads.openwrt.org).
#
# The SDK tarball is fetched once into ./.cache/sdk/ and reused, so subsequent
# runs do fast incremental builds (feeds, dl/, build_dir/ and staging_dir/ are
# all cached). Requires gawk on the host (OpenWrt's scan scripts use GNU awk).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_URL="${1:-https://downloads.openwrt.org/releases/25.12.0/targets/x86/64/openwrt-sdk-25.12.0-x86-64_gcc-14.3.0_musl.Linux-x86_64.tar.zst}"

CACHE_DIR="${SCRIPT_DIR}/.cache"
SDK_CACHE_DIR="${CACHE_DIR}/sdk"
OUT_DIR="${SCRIPT_DIR}/bin"
SRC_PKG_DIR="${SCRIPT_DIR}/wtp"

SDK_ARCHIVE="$(basename "${SDK_URL}")"
SDK_NAME="${SDK_ARCHIVE%.tar.zst}"
SDK_DIR="${SDK_CACHE_DIR}/${SDK_NAME}"

mkdir -p "${OUT_DIR}" "${SDK_CACHE_DIR}"

if ! command -v gawk >/dev/null 2>&1; then
  echo "error: gawk (GNU awk) is required to build the OpenWrt SDK." >&2
  echo "       Install it with:  sudo apt-get install -y gawk" >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# 1. Fetch & unpack the SDK tarball once.
# ---------------------------------------------------------------------------
if [ ! -f "${SDK_DIR}/Makefile" ]; then
  echo "==> Downloading SDK: ${SDK_URL}"
  wget -q --show-progress -c "${SDK_URL}" -O "${SDK_CACHE_DIR}/${SDK_ARCHIVE}"
  echo "==> Unpacking SDK..."
  rm -rf "${SDK_DIR}"
  tar --zstd -xf "${SDK_CACHE_DIR}/${SDK_ARCHIVE}" -C "${SDK_CACHE_DIR}"
  if [ ! -f "${SDK_DIR}/Makefile" ]; then
    echo "error: SDK unpacked to unexpected path; expected ${SDK_DIR}" >&2
    echo "       Check the top directory of the archive." >&2
    exit 1
  fi
else
  echo "==> Reusing SDK at ${SDK_DIR}"
fi

pushd "${SDK_DIR}" >/dev/null

# ---------------------------------------------------------------------------
# 2. Install feeds so the dependency packages exist under package/.
# ---------------------------------------------------------------------------
if [ ! -d "package/libpcap" ]; then
  echo "==> Installing base + packages feeds..."
  ./scripts/feeds update base packages >/dev/null
  ./scripts/feeds install -a -p base >/dev/null
  ./scripts/feeds install -a -p packages >/dev/null
else
  echo "==> Feeds already installed."
fi

# ---------------------------------------------------------------------------
# 3. Add the capwap-wtp package (Makefile + init/config files).
# ---------------------------------------------------------------------------
PKG_DIR="package/capwap-wtp"
mkdir -p "${PKG_DIR}/files"
cp "${SRC_PKG_DIR}/Makefile" "${PKG_DIR}/Makefile"
[ -f "${PKG_DIR}/files/capwap-wtp.init" ]   || cp "${SRC_PKG_DIR}/files/capwap-wtp.init"   "${PKG_DIR}/files/"
[ -f "${PKG_DIR}/files/capwap-wtp.config" ] || cp "${SRC_PKG_DIR}/files/capwap-wtp.config" "${PKG_DIR}/files/"

# ---------------------------------------------------------------------------
# 4. Configure: base target + enable capwap-wtp.
# ---------------------------------------------------------------------------
echo "==> Configuring OpenWrt build..."
if ! grep -q "^CONFIG_TARGET_x86_64=y" .config 2>/dev/null; then
  make defconfig >/dev/null
fi
# Enable capwap-wtp as a module (must persist across defconfig regeneration).
if ! grep -q "^CONFIG_PACKAGE_capwap-wtp=m" .config 2>/dev/null; then
  echo "CONFIG_PACKAGE_capwap-wtp=m" >> .config
  make defconfig >/dev/null
fi

# ---------------------------------------------------------------------------
# 5. Build dependency libraries first, then capwap-wtp.
# ---------------------------------------------------------------------------
echo "==> Building dependency libraries..."
DEPS=(libpcap libuci libubox libiwinfo libopenssl)
for lib in "${DEPS[@]}"; do
  if [ -d "package/${lib}" ]; then
    echo "    - ${lib}"
    make -j"$(nproc)" "package/${lib}/compile" >/dev/null
    make -j"$(nproc)" "package/${lib}/install" >/dev/null
  fi
done

echo "==> Building capwap-wtp..."
make -j"$(nproc)" package/capwap-wtp/compile V=s
make package/capwap-wtp/index >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
# 6. Copy the resulting IPK out.
# ---------------------------------------------------------------------------
# OpenWrt 25.x uses apk as the package backend (producing .apk); older releases
# produce .ipk. Match either so the script works across versions.
rm -f "${OUT_DIR}"/capwap-wtp*.ipk "${OUT_DIR}"/capwap-wtp*.apk
find bin/packages \( -name "capwap-wtp*.ipk" -o -name "capwap-wtp*.apk" \) -exec cp -v {} "${OUT_DIR}"/ \;

popd >/dev/null

echo "==> Done (IPK in ${OUT_DIR}):"
ls -lh "${OUT_DIR}"