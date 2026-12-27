#!/usr/bin/env bash
#
# Build capwap-wtp into an OpenWrt package using a Docker image based on the
# generic OpenWrt 25.12 SDK (see ./Dockerfile).
#
# The image bakes the whole built target tree (kernel + default package set +
# the specified dependency libs) into /builder. capwap-wtp is NOT part of the
# image: this script mounts the wtp/ package tree into a throwaway container and
# builds it there, emitting the resulting .apk/.ipk into ./bin.
#
# Speed: because the image already contains an up-to-date build_dir/staging_dir/
# bin/targets, `make package/capwap-wtp/compile` sees the kernel + target output
# as built and skips the multi-minute kernel/module repackaging — the package
# itself compiles in a few seconds. The one-time cost is the (slow) image build,
# which is reused across every downstream build.
#
# Usage:
#   ./build-docker.sh [--build] [image-name]
#     --build     force a (re)build of the SDK image even if it exists
#     image-name  image to build/use (default: capwap/sdk:25)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="capwap/sdk:25"
FORCE_BUILD=0
for a in "$@"; do
  case "$a" in
    --build) FORCE_BUILD=1 ;;
    *)       IMAGE="$a" ;;
  esac
done
OUT_DIR="${SCRIPT_DIR}/bin"

mkdir -p "${OUT_DIR}"

# The SDK image is built once (and rebuilt only on --build or if missing). We do
# NOT keep a persistent container or shadow /builder/{build_dir,staging_dir,dl}
# with volumes: the image already carries the full built tree, and a throwaway
# `docker run` inherits it directly, so the compile sees an up-to-date target.
if [ "${FORCE_BUILD}" -eq 1 ] || ! docker image inspect "${IMAGE}" >/dev/null 2>&1; then
  echo "==> Building SDK image ${IMAGE} (generic SDK + baked full target build)"
  docker build -t "${IMAGE}" "${SCRIPT_DIR}"
else
  echo "==> Reusing SDK image ${IMAGE}"
fi

echo "==> Building capwap-wtp inside ${IMAGE}"
docker run --rm \
  -v "${SCRIPT_DIR}/wtp":/builder/package/capwap-wtp:ro \
  -v "${OUT_DIR}":/out \
  -w /builder \
  "${IMAGE}" \
  /bin/sh -c 'make package/capwap-wtp/compile \
              && cp -v bin/packages/x86_64/base/capwap-wtp-*.apk /out/ 2>/dev/null \
              || cp -v bin/packages/x86_64/base/capwap-wtp-*.ipk /out/'

echo "==> Result in ${OUT_DIR}:"
ls -lh "${OUT_DIR}"/capwap-wtp*.apk "${OUT_DIR}"/capwap-wtp*.ipk 2>/dev/null || true