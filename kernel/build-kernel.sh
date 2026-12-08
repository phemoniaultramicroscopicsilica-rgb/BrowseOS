#!/usr/bin/env bash
# Optional: build a custom BrowseOS kernel as .deb packages, then pass them to build.sh.
#   ./kernel/build-kernel.sh 6.12.30            (use the newest 6.12.y from kernel.org)
#   sudo KERNEL_DEBS=$PWD/out/kernel ./build.sh
# Host needs: build-essential bc bison flex libssl-dev libelf-dev libncurses-dev dwarves rsync kmod cpio debhelper
set -euo pipefail
KVER="${1:?usage: build-kernel.sh <kernel version, e.g. 6.12.30>}"
cd "$(dirname "$0")/.."; ROOT="$PWD"; WORK="$ROOT/out/kernel-build"; mkdir -p "$WORK" "$ROOT/out/kernel"
cd "$WORK"
[ -f "linux-$KVER.tar.xz" ] || curl -fLO "https://cdn.kernel.org/pub/linux/kernel/v${KVER%%.*}.x/linux-$KVER.tar.xz"
[ -d "linux-$KVER" ] || tar xf "linux-$KVER.tar.xz"
cd "linux-$KVER"
BASE="/boot/config-$(uname -r)"
if [ -f "$BASE" ]; then cp "$BASE" .config; else make defconfig; fi
scripts/config --disable DEBUG_INFO --disable SYSTEM_TRUSTED_KEYS --disable SYSTEM_REVOCATION_KEYS
scripts/kconfig/merge_config.sh -m .config "$ROOT/kernel/browseos.fragment"
make olddefconfig
make -j"$(nproc)" bindeb-pkg LOCALVERSION=-browseos
mv ../linux-image-*.deb "$ROOT/out/kernel/"
echo "Kernel packages in $ROOT/out/kernel (the -dbg package is not needed)"; rm -f "$ROOT"/out/kernel/*-dbg_*.deb
