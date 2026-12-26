#!/usr/bin/env bash
#
# Nuke everything this feed produces: build artifacts, container caches, Docker
# build containers and Docker images.
#
# This removes:
#   * the local IPK output   (./bin,       .gitignored)
#   * the Docker toolchain   (./.cache,    .gitignored)
#   * the SDK build container (wtp-ipk-build-*)
#   * the SDK Docker image(s) used by build-ipk.sh / run.sh
#
# The shared SDK image (e.g. openwrt/sdk:x86-64-23.05.5) is also removed, so any
# subsequent build pulls it afresh. Pass an SDK image to scope removal to that
# image; by default every openwrt/sdk image found is removed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

SDK_IMAGE="${1:-}"

# ---------------------------------------------------------------------------
# 1. Local build artifacts & caches.
# ---------------------------------------------------------------------------
echo "==> Removing local build artifacts (bin/) and toolchain cache (.cache/)..."
rm -rf "${SCRIPT_DIR}/bin" "${SCRIPT_DIR}/.cache"
echo "    removed bin/ and .cache/"

# ---------------------------------------------------------------------------
# 2. Docker build containers.
# ---------------------------------------------------------------------------
echo "==> Removing Docker build containers (wtp-ipk-build-*)..."
# Match by the exact name prefix used by build-ipk.sh / run.sh, independent of
# image tag.
docker ps -aq --filter "name=^(/)?wtp-ipk-build-" | while read -r id; do
  [ -n "$id" ] || continue
  name="$(docker inspect -f '{{.Name}}' "$id" | sed 's#^/##')"
  echo "    removing container ${name} (${id})"
  docker rm -f "$id" >/dev/null
done

# ---------------------------------------------------------------------------
# 3. Docker images.
# ---------------------------------------------------------------------------
if [ -n "${SDK_IMAGE}" ]; then
  echo "==> Removing Docker image ${SDK_IMAGE}..."
  docker rmi -f "${SDK_IMAGE}" >/dev/null 2>&1 || \
    echo "    image ${SDK_IMAGE} not present; nothing to remove."
else
  echo "==> Removing Docker openwrt/sdk images..."
  # Identify sdk images by repository "openwrt/sdk".
  docker images --format '{{.Repository}}:{{.Tag}}' | grep -x 'openwrt/sdk:[^ ]*' | while read -r img; do
    echo "    removing image ${img}"
    docker rmi -f "$img" >/dev/null 2>&1 || echo "    (skipped ${img})"
  done
fi

echo "==> Clean complete."