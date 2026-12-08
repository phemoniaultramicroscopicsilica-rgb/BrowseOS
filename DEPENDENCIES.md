# Dependencies

## Build host (Debian 12/13 or Ubuntu 22.04+, x86-64, root, internet, ~15 GB free)

    sudo apt install mmdebstrap parted rsync dosfstools e2fsprogs grub-pc-bin grub-efi-amd64-bin \
                     qemu-system-x86 ovmf udev util-linux

Optional custom kernel: `build-essential bc bison flex libssl-dev libelf-dev libncurses-dev dwarves cpio debhelper`.
Do not run the build inside an unprivileged container: it needs loop devices (`losetup --partscan`).

## Inside the image (see `packages.list`)

| Role | Packages |
|---|---|
| Kernel / init | linux-image-amd64, initramfs-tools, systemd, udev |
| Graphics | sway (Wayland compositor), waybar (status bar), wvkbd (on-screen keyboard), Mesa (DRI, EGL, Vulkan, VA-API), intel-media-va-driver-non-free |
| Browser | chromium (Debian build, H.264/AAC/VP9/AV1/Opus/FLAC via bundled FFmpeg) |
| Audio | pipewire, pipewire-pulse, wireplumber, libspa-0.2-bluetooth, bluez |
| Network | network-manager, wpasupplicant, wireless-regdb, iw, rfkill |
| Firmware | firmware-linux, firmware-iwlwifi, firmware-realtek, firmware-atheros, firmware-brcm80211, firmware-misc-nonfree, CPU microcode |
| Shell UI | python3 (stdlib only), brightnessctl, sudo, polkitd |

No npm, pip or compiled code of our own: the shell is one Python file plus static HTML/CSS/JS.
