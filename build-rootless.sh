#!/usr/bin/env bash
# BrowseOS rootless image builder (UEFI only). No sudo, no loop devices, no mounts.
#   bash build-rootless.sh            -> out/browseos.img
#   SMOKE=1 bash build-rootless.sh    -> out/browseos-smoke.img
# Options: SUITE MIRROR IMG_SIZE_MB(default 8192) DEBUG_ROOT_PW KERNEL_DEBS ROOTFS_TAR(reuse an existing rootfs tarball)
# Needs installed: mmdebstrap uidmap fakeroot fdisk(sfdisk) e2fsprogs(mke2fs) dosfstools mtools
#                  and unprivileged user namespaces enabled. See README for how to check.
set -euo pipefail
cd "$(dirname "$0")"
export BROWSEOS_SRC="$PWD"
SUITE="${SUITE:-trixie}"; MIRROR="${MIRROR:-http://deb.debian.org/debian}"
IMG_SIZE_MB="${IMG_SIZE_MB:-8192}"; OUT="${OUT:-$PWD/out}"; SMOKE="${SMOKE:-0}"
export DEBUG_ROOT_PW="${DEBUG_ROOT_PW:-}" KERNEL_DEBS="${KERNEL_DEBS:-}"

[ "$(id -u)" != 0 ] || echo "note: running as root; build.sh is the normal path then" >&2
need=(fakeroot sfdisk mke2fs mkfs.vfat mcopy mmd truncate dd tar); [ -n "${ROOTFS_TAR:-}" ] || need+=(mmdebstrap)
miss=(); for c in "${need[@]}"; do command -v "$c" >/dev/null || miss+=("$c"); done
[ ${#miss[@]} -eq 0 ] || { echo "Missing tools: ${miss[*]} (packages: mmdebstrap uidmap fakeroot fdisk e2fsprogs dosfstools mtools)" >&2; exit 1; }

mkdir -p "$OUT"; WORK="$OUT/rootless"; rm -rf "$WORK"; mkdir -p "$WORK"
IMG="$OUT/browseos.img"; EXTRA=""
if [ "$SMOKE" = 1 ]; then IMG="$OUT/browseos-smoke.img"; EXTRA="console=tty0 console=ttyS0,115200 browseos.smoke browseos.safegfx"; fi

# --- GRUB (UEFI) files: use the system ones, or download the .debs and unpack them without root
GRUB_MKIMAGE="$(command -v grub-mkimage || true)"; GRUB_DIR=/usr/lib/grub/x86_64-efi
if [ -z "$GRUB_MKIMAGE" ] || [ ! -d "$GRUB_DIR" ]; then
    echo "==> Fetching GRUB without root"
    ( cd "$WORK" && apt-get download grub-efi-amd64-bin grub-common && for d in grub-*.deb; do dpkg-deb -x "$d" grub-x; done )
    GRUB_MKIMAGE="$WORK/grub-x/usr/bin/grub-mkimage"; GRUB_DIR="$WORK/grub-x/usr/lib/grub/x86_64-efi"
fi

# --- 1. root filesystem as a tarball (user namespace, no root)
if [ -z "${ROOTFS_TAR:-}" ]; then
    echo "==> [1/4] Building root filesystem ($SUITE) rootless"
    PKGS="$(grep -vE '^\s*(#|$)' packages.list)"
    [ -z "$KERNEL_DEBS" ] || PKGS="$(echo "$PKGS" | grep -vx 'linux-image-amd64')"
    PKGS="$(echo "$PKGS" | tr '\n' ',' | sed 's/,$//')"
    mmdebstrap --mode=unshare --variant=minbase \
        --components="main contrib non-free non-free-firmware" \
        --aptopt='APT::Install-Recommends "false"' --include="$PKGS" \
        --customize-hook='"$BROWSEOS_SRC"/scripts/customize.sh "$1"' \
        "$SUITE" "$WORK/rootfs.tar" "$MIRROR"
    ROOTFS_TAR="$WORK/rootfs.tar"
fi

# --- 2. layout: 1 MiB gap | ESP 512 MiB | root (rest, minus 1 MiB for the backup GPT)
ROOT_START=513; ROOT_MB=$((IMG_SIZE_MB - ROOT_START - 1))
[ "$ROOT_MB" -gt 2048 ] || { echo "IMG_SIZE_MB too small" >&2; exit 1; }
ROOT_UUID="$(cat /proc/sys/kernel/random/uuid)"

echo "==> [2/4] Assembling root filesystem image (fakeroot keeps root ownership)"
mkdir -p "$WORK/root"
fakeroot -- bash -ec '
    tar -xpf "$1" -C "$2" --exclude="./dev/*" --numeric-owner
    mkdir -p "$2/boot/efi" "$2/boot/grub"
    cat > "$2/etc/fstab" <<FSTAB
UUID=$3  /          ext4  defaults,noatime,errors=remount-ro  0 1
LABEL=BROWSEOSEFI  /boot/efi  vfat  umask=0077,nofail          0 2
tmpfs    /tmp       tmpfs defaults,nosuid,nodev,size=25%      0 0
FSTAB
    CMD="root=UUID=$3 ro quiet loglevel=3 systemd.show_status=0 rd.udev.log_level=3 $4"
    cat > "$2/boot/grub/grub.cfg" <<GRUBCFG
set default=0
set timeout=1
set timeout_style=hidden
menuentry "BrowseOS" {
    linux /vmlinuz $CMD
    initrd /initrd.img
}
menuentry "BrowseOS (safe graphics: software rendering)" {
    linux /vmlinuz $CMD browseos.safegfx
    initrd /initrd.img
}
GRUBCFG
    test -e "$2/vmlinuz" && test -e "$2/initrd.img" || { echo "ERROR: /vmlinuz or /initrd.img missing in rootfs" >&2; exit 1; }
    truncate -s "${5}M" "$6"
    mke2fs -q -t ext4 -L browseos-root -U "$3" -d "$2" "$6"
' _ "$ROOTFS_TAR" "$WORK/root" "$ROOT_UUID" "$EXTRA" "$ROOT_MB" "$WORK/root.ext4"

echo "==> [3/4] Building EFI system partition"
cat > "$WORK/early.cfg" <<CFG
search --no-floppy --fs-uuid --set=root $ROOT_UUID
set prefix=(\$root)/boot/grub
configfile \$prefix/grub.cfg
CFG
"$GRUB_MKIMAGE" -O x86_64-efi -d "$GRUB_DIR" -o "$WORK/bootx64.efi" -p /boot/grub -c "$WORK/early.cfg" \
    part_gpt part_msdos fat ext2 normal search search_fs_uuid configfile linux boot echo gzio all_video efi_gop
truncate -s 512M "$WORK/esp.img"
mkfs.vfat -F32 -n BROWSEOSEFI "$WORK/esp.img" >/dev/null
mmd -i "$WORK/esp.img" ::/EFI ::/EFI/BOOT
mcopy -i "$WORK/esp.img" "$WORK/bootx64.efi" ::/EFI/BOOT/BOOTX64.EFI

echo "==> [4/4] Writing $IMG"
rm -f "$IMG"; truncate -s "${IMG_SIZE_MB}M" "$IMG"
sfdisk --quiet "$IMG" <<PT
label: gpt
start=1MiB, size=512MiB, type=U, name="ESP"
start=${ROOT_START}MiB, size=${ROOT_MB}MiB, type=L, name="root"
PT
dd if="$WORK/esp.img"  of="$IMG" bs=1M seek=1 conv=notrunc status=none
dd if="$WORK/root.ext4" of="$IMG" bs=1M seek="$ROOT_START" conv=notrunc status=none
rm -rf "$WORK"
echo "Done: $IMG  (UEFI only; test with ./scripts/qemu-run.sh)"
echo "USB: dd if=$IMG of=/dev/sdX bs=4M status=progress conv=fsync   (that step needs your own device permissions)"
