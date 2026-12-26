#!/bin/sh
# Inner runner executed inside the OpenWrt SDK container by capwap.feed/run.sh.
# Resolves the musl rootfs + toolchain and execs the installed capwap-wtp
# daemon through the musl loader with the rootfs libraries, mirroring how
# procd would launch it on a real OpenWrt device.
set -e

ROOT="$(ls -d /builder/staging_dir/target-*_musl/root-* | head -1)"
TL="$(ls -d /builder/staging_dir/toolchain-*_musl | head -1)"

exec env LD_LIBRARY_PATH="${TL}/lib:${ROOT}/lib" \
    "${ROOT}/lib/ld-musl-x86_64.so.1" "${ROOT}/usr/sbin/capwap-wtp"