#!/usr/bin/env bash
#
# Nuke everything this feed produces: build artifacts, container caches, Docker
# build containers and Docker images.
#
# This removes:
#   * the local package output (./bin,     .gitignored)
#   * the SDK toolchain cache  (./.cache,  .gitignored)
#   * the SDK build/run containers (wtp-ipk-build-*, wtp-ipk-run-*)
#   * the SDK image(s) used by build-docker.sh / run.sh
#
# The shared SDK image (e.g. capwap/sdk:25) is also removed, so any subsequent
# build pulls/bakes it afresh. Pass an SDK image to scope removal to that image;
# by default the capwap/sdk and openwrt/sdk images found are removed.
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
# 2. Docker build/run containers.
# ---------------------------------------------------------------------------
echo "==> Removing Docker containers (wtp-ipk-build-*, wtp-ipk-run-*)..."
# Match by the exact name prefixes used by build-docker.sh / run.sh, independent
# of image tag.
docker ps -aq --filter "name=^(/)?wtp-ipk-" | while read -r id; do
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
  echo "==> Removing Docker openwrt/sdk + capwap/sdk images..."
  # Identify SDK images by repository "openwrt/sdk" or "capwap/sdk".
  docker images --format '{{.Repository}}:{{.Tag}}' \
    | grep -E '^(openwrt/sdk|capwap/sdk):' | while read -r img; do
    echo "    removing image ${img}"
    docker rmi -f "$img" >/dev/null 2>&1 || echo "    (skipped ${img})"
  done
fi

echo "==> Clean complete."