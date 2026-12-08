#!/usr/bin/env bash
# Boot the image in QEMU/OVMF.   ./scripts/qemu-run.sh [image] [gui|smoke]
# GL=0 ./scripts/qemu-run.sh   -> plain VGA (use the "safe graphics" GRUB entry or the smoke image)
set -euo pipefail
cd "$(dirname "$0")/.."
IMG="${1:-out/browseos.img}"; MODE="${2:-gui}"
if [ "${ARCH:-amd64}" = arm64 ]; then   # ARCH=arm64 ./scripts/qemu-run.sh out/browseos-arm64.img [gui|smoke]
    FW=""; for f in /usr/share/AAVMF/AAVMF_CODE.fd /usr/share/qemu-efi-aarch64/QEMU_EFI.fd; do [ -f "$f" ] && FW="$f" && break; done
    [ -n "$FW" ] || { echo "Install qemu-efi-aarch64" >&2; exit 1; }
    A=(-M virt -cpu max -m 4096 -smp 4 -bios "$FW" -drive "file=$IMG,format=raw,if=virtio" -device virtio-gpu-pci
       -device qemu-xhci -device usb-kbd -device usb-tablet -netdev user,id=n0 -device virtio-net-pci,netdev=n0)
    [ -w /dev/kvm ] && [ "$(uname -m)" = aarch64 ] && A=(-enable-kvm "${A[@]/-cpu max/-cpu host}")
    if [ "$MODE" = smoke ]; then
        LOG="$(mktemp)"; timeout 900 qemu-system-aarch64 "${A[@]}" -display none -serial mon:stdio | tee "$LOG" || true
        grep -aq "BROWSEOS-SMOKE RESULT PASS" "$LOG" && { echo "SMOKE TEST: PASS"; exit 0; }; echo "SMOKE TEST: FAIL"; exit 1
    fi
    exec qemu-system-aarch64 "${A[@]}" -display gtk
fi
OVMF=""; for f in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd /usr/share/ovmf/OVMF.fd; do [ -f "$f" ] && OVMF="$f" && break; done
[ -n "$OVMF" ] || { echo "Install the 'ovmf' package" >&2; exit 1; }
ACCEL=(); [ -w /dev/kvm ] && ACCEL=(-enable-kvm -cpu host)
COMMON=("${ACCEL[@]}" -m 4096 -smp 4 -drive "if=pflash,format=raw,readonly=on,file=$OVMF"
        -drive "file=$IMG,format=raw,if=virtio" -device qemu-xhci -device usb-tablet -device usb-kbd
        -netdev user,id=n0 -device virtio-net-pci,netdev=n0 -device intel-hda -device hda-duplex)
if [ "$MODE" = smoke ]; then
    LOG="$(mktemp)"
    timeout 600 qemu-system-x86_64 "${COMMON[@]}" -vga std -display none -serial mon:stdio | tee "$LOG" || true
    grep -a "BROWSEOS-SMOKE" "$LOG" || true
    grep -aq "BROWSEOS-SMOKE RESULT PASS" "$LOG" && { echo "SMOKE TEST: PASS"; exit 0; }
    echo "SMOKE TEST: FAIL"; exit 1
fi
if [ "${GL:-1}" = 1 ]; then DISP=(-device virtio-vga-gl -display gtk,gl=on); else DISP=(-vga std -display gtk); fi
exec qemu-system-x86_64 "${COMMON[@]}" "${DISP[@]}"
