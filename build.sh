#!/usr/bin/env bash
# BrowseOS image builder. Run as root on a Debian/Ubuntu x86-64 host with network access:
#   sudo ./build.sh                 -> out/browseos.img
#   sudo SMOKE=1 ./build.sh         -> out/browseos-smoke.img (serial-console boot test image)
#   sudo ARCH=arm64 ./build.sh      -> out/browseos-arm64.img (UEFI arm64: VMs, SystemReady/UEFI boards)
# Options (environment): ARCH=amd64|arm64 SUITE=trixie MIRROR=... IMG_SIZE=8G DEBUG_ROOT_PW=secret KERNEL_DEBS=/path/to/debs
set -euo pipefail
cd "$(dirname "$0")"
export BROWSEOS_SRC="$PWD"

[ "$(id -u)" = 0 ] || { echo "Run as root: sudo ./build.sh" >&2; exit 1; }
SUITE="${SUITE:-trixie}"
MIRROR="${MIRROR:-http://deb.debian.org/debian}"
IMG_SIZE="${IMG_SIZE:-8G}"
OUT="${OUT:-$PWD/out}"
SMOKE="${SMOKE:-0}"
ARCH="${ARCH:-amd64}"
case "$ARCH" in
    amd64) GRUB_EFI=x86_64-efi; SERIAL=ttyS0; SUFFIX="" ;;
    arm64) GRUB_EFI=arm64-efi;  SERIAL=ttyAMA0; SUFFIX="-arm64" ;;
    *) echo "ARCH must be amd64 or arm64" >&2; exit 1 ;;
esac
export DEBUG_ROOT_PW="${DEBUG_ROOT_PW:-}"
export KERNEL_DEBS="${KERNEL_DEBS:-}"

for c in mmdebstrap parted losetup mkfs.vfat mkfs.ext4 grub-install blkid rsync truncate udevadm; do
    command -v "$c" >/dev/null || { echo "Missing host tool: $c (see DEPENDENCIES.md)" >&2; exit 1; }
done
[ "$ARCH" = arm64 ] || [ -d /usr/lib/grub/i386-pc ] || { echo "Missing grub-pc-bin on host" >&2; exit 1; }
[ -d "/usr/lib/grub/$GRUB_EFI" ] || { echo "Missing GRUB $GRUB_EFI modules on host (grub-efi-${ARCH}-bin)" >&2; exit 1; }
if [ "$ARCH" = arm64 ] && [ "$(uname -m)" != aarch64 ]; then
    command -v qemu-aarch64-static >/dev/null || { echo "Cross-building arm64 needs qemu-user-static and binfmt-support" >&2; exit 1; }
fi

IMG="$OUT/browseos$SUFFIX.img"; EXTRA_CMDLINE=""
if [ "$SMOKE" = 1 ]; then IMG="$OUT/browseos-smoke$SUFFIX.img"; EXTRA_CMDLINE="console=tty0 console=$SERIAL,115200 browseos.smoke browseos.safegfx"; fi
ROOTFS="$OUT/rootfs"; MNT="$OUT/mnt"
mkdir -p "$OUT"; rm -rf "$ROOTFS"

# Package list (skip comments/blank lines). A custom kernel replaces the stock one.
PKGS="$(grep -vE '^\s*(#|$)' packages.list)"
if [ "$ARCH" = arm64 ]; then
    PKGS="$(echo "$PKGS" | grep -vxE 'linux-image-amd64|amd64-microcode|intel-microcode|intel-media-va-driver-non-free|firmware-iwlwifi')"
    PKGS="$PKGS"$'\n'"linux-image-arm64"
fi
if [ -n "$KERNEL_DEBS" ]; then PKGS="$(echo "$PKGS" | grep -vxE 'linux-image-(amd64|arm64)')"; fi
PKGS="$(echo "$PKGS" | tr '\n' ',' | sed 's/,$//')"

echo "==> [1/3] Building root filesystem ($SUITE)"
mmdebstrap --keyring=/usr/share/keyrings/debian-archive-keyring.gpg --variant=minbase --architectures="$ARCH" \
    --components="main contrib non-free non-free-firmware" \
    --aptopt='APT::Install-Recommends "false"' \
    --include="$PKGS" \
    --customize-hook='"$BROWSEOS_SRC"/scripts/customize.sh "$1"' \
    "$SUITE" "$ROOTFS" "$MIRROR"

echo "==> [2/3] Partitioning $IMG ($IMG_SIZE)"
rm -f "$IMG"; truncate -s "$IMG_SIZE" "$IMG"
parted -s "$IMG" mklabel gpt \
    mkpart bios 1MiB 3MiB set 1 bios_grub on \
    mkpart ESP fat32 3MiB 515MiB set 2 esp on \
    mkpart root ext4 515MiB 100%
LOOP="$(losetup --find --show --partscan "$IMG")"
cleanup() { umount -R "$MNT" 2>/dev/null || true; losetup -d "$LOOP" 2>/dev/null || true; }
trap cleanup EXIT
udevadm settle
mkfs.vfat -F32 -n BROWSEOSEFI "${LOOP}p2" >/dev/null
mkfs.ext4 -q -F -L browseos-root "${LOOP}p3"
ROOT_UUID="$(blkid -s UUID -o value "${LOOP}p3")"
ESP_UUID="$(blkid -s UUID -o value "${LOOP}p2")"

echo "==> [3/3] Installing system and bootloader"
mkdir -p "$MNT"; mount "${LOOP}p3" "$MNT"
rsync -aHAX --numeric-ids "$ROOTFS"/ "$MNT"/
mkdir -p "$MNT/boot/efi" "$MNT/boot/grub"
mount "${LOOP}p2" "$MNT/boot/efi"
cat > "$MNT/etc/fstab" <<FSTAB
UUID=$ROOT_UUID  /          ext4  defaults,noatime,errors=remount-ro  0 1
UUID=$ESP_UUID   /boot/efi  vfat  umask=0077,nofail                   0 2
tmpfs            /tmp       tmpfs defaults,nosuid,nodev,size=25%      0 0
FSTAB

[ "$ARCH" = arm64 ] || grub-install --target=i386-pc --boot-directory="$MNT/boot" --modules="part_gpt ext2" "$LOOP"
grub-install --target="$GRUB_EFI" --efi-directory="$MNT/boot/efi" --boot-directory="$MNT/boot" \
    --removable --no-nvram --modules="part_gpt ext2"
CMD="root=UUID=$ROOT_UUID ro quiet loglevel=3 systemd.show_status=0 rd.udev.log_level=3 $EXTRA_CMDLINE"
cat > "$MNT/boot/grub/grub.cfg" <<GRUBCFG
set default=0
set timeout=1
set timeout_style=hidden
menuentry "BrowseOS" {
    search --no-floppy --fs-uuid --set=root $ROOT_UUID
    linux /vmlinuz $CMD
    initrd /initrd.img
}
menuentry "BrowseOS (safe graphics: software rendering)" {
    search --no-floppy --fs-uuid --set=root $ROOT_UUID
    linux /vmlinuz $CMD browseos.safegfx
    initrd /initrd.img
}
GRUBCFG
test -e "$MNT/vmlinuz" && test -e "$MNT/initrd.img" || { echo "ERROR: kernel/initrd symlinks missing in rootfs" >&2; exit 1; }
sync
cleanup; trap - EXIT
echo
echo "Done: $IMG"
echo "Write to USB: sudo dd if=$IMG of=/dev/sdX bs=4M status=progress conv=fsync   (double-check sdX!)"
