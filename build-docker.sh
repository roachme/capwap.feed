#!/usr/bin/env bash
#
# Build capwap-wtp into an OpenWrt package using a Docker image based on the
# generic OpenWrt 25.12 SDK (see ./Dockerfile) that has the dependency libraries
# (libpcap, libuci, libubox, libopenssl, libiwinfo) pre-staged.
#
# The image itself is a plain SDK with deps baked in. capwap-wtp is NOT part of
# the image: this script mounts the wtp/ package tree into the running container
# and builds it there, emitting the resulting .apk/.ipk into ./bin.
#
# Usage:
#   ./build-docker.sh [image-name]
#     image-name   image to build/use (default: capwap/sdk:25)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="${1:-capwap/sdk:25}"
OUT_DIR="${SCRIPT_DIR}/bin"

mkdir -p "${OUT_DIR}"

echo "==> Building image ${IMAGE} (generic SDK + pre-staged deps)"
docker build -t "${IMAGE}" "${SCRIPT_DIR}"

echo "==> Building capwap-wtp inside ${IMAGE}"
docker run --rm \
  -v "${SCRIPT_DIR}/wtp":/builder/package/capwap-wtp:ro \
  -v "${OUT_DIR}":/out \
  -w /builder \
  "${IMAGE}" \
  /bin/sh -c 'make package/capwap-wtp/compile V=s \
              && cp -v bin/packages/x86_64/base/capwap-wtp-*.apk /out/ 2>/dev/null \
              || cp -v bin/packages/x86_64/base/capwap-wtp-*.ipk /out/'

echo "==> Result in ${OUT_DIR}:"
ls -lh "${OUT_DIR}"/capwap-wtp*.apk "${OUT_DIR}"/capwap-wtp*.ipk 2>/dev/null || true