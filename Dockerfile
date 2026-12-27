# Generic OpenWrt 25.12 x86_64 SDK image.
#
# Bases on the official openwrt/sdk:latest "worker" image (which downloads,
# verifies and unpacks the real SDK tarball into /builder and already has the
# host build tools), then pre-installs the OpenWrt feeds and pre-builds/
# pre-stages a set of target libraries into staging_dir so downstream package
# builds compile quickly without re-fetching feeds or the toolchain.
#
# The exact set of pre-built libraries is controlled by the SDK_LIBS build arg.
# Override it when building your own image, e.g.:
#   docker build --build-arg SDK_LIBS="libpcap libuci libubox openssl iwinfo" -t capwap/sdk:25 .
#
# By default a FULL target build is also baked in (kernel + every package the
# default .config selects, including the ~900 kmod-* modules), so that bin/targets
# and the whole build_dir/staging_dir tree already exist in the image. Downstream
# `make package/<x>/compile` then sees an up-to-date tree and skips the multi-minute
# kernel/target repackaging instead of re-doing it on every invocation. Set
# FULL_BUILD=0 to keep the image build faster (libs only; downstream builds will
# redo the whole target build each time).
#
# This image intentionally contains NO application package; a package source
# tree (or feed) is copied in by the build script / used at build time.
FROM openwrt/sdk:latest

# Which SDK release/target to fetch via the base image's setup.sh.
ENV VERSION_PATH=releases/25.12.0 \
    TARGET=x86/64 \
    DOWNLOAD_FILE='sdk-.*.Linux-x86_64.tar.[xz|zst]'

# Feed-package basenames (under package/feeds/base) to pre-build & pre-stage.
ARG SDK_LIBS="libpcap libubox uci openssl iwinfo"
# Bake a full target build (kernel + whole default package set) into the image.
ARG FULL_BUILD=1

WORKDIR /builder

# Download, verify and unpack the SDK. Run as buildbot (the owner of /builder)
# so the unpacked tree stays owned by buildbot and later steps can write into
# it. /builder is owned by buildbot in the base image, so no chown is needed.
RUN bash /builder/setup.sh

# Install feeds so the requested library packages become buildable targets in
# package/feeds/, then configure the base x86_64 target.
RUN cd /builder \
    && ./scripts/feeds update base packages >/dev/null \
    && ./scripts/feeds install -a -p base >/dev/null \
    && ./scripts/feeds install -a -p packages >/dev/null \
    && make defconfig >/dev/null

# Pre-build & pre-stage each requested library into staging_dir.
# For feed packages, `make .../compile` alone stages the built libs+headers
# into staging_dir/usr/{include,lib} (there is no separate `install` target).
RUN cd /builder \
    && for d in $SDK_LIBS; do \
         if [ ! -e "package/feeds/base/$d" ]; then \
           echo "error: library '$d' not found in the base feed" >&2; exit 1; \
         fi; \
         make -j"$(nproc)" "package/feeds/base/$d/compile" >/dev/null || exit 1; \
       done

# Optionally bake the full target tree (kernel + whole default package set,
# including all kmod-* modules, with bin/targets pre-generated). This is the
# expensive step (~10+ min) that makes every subsequent downstream build cheap:
# the image's build_dir/staging_dir/bin are already fully up-to-date, so
# `make package/<x>/compile` skips the kernel/target repackaging.
RUN if [ "${FULL_BUILD}" = 1 ]; then \
      cd /builder \
      && echo "==> Baking full target build into image (this takes a while)..." \
      && make -j"$(nproc)" >/dev/null; \
    fi

# Default: print confirmation. Application builds are driven by build scripts.
CMD ["/bin/sh", "-c", "echo 'OpenWrt SDK image ready'; ls /builder/staging_dir/target-*/usr/include | head"]