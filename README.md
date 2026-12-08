# BrowseOS

A bootable, internet-only operating system image: Linux + Wayland + Chromium, booting straight into a touch-friendly
browsing shell. No desktop, no terminal needed in normal use.

## Status: written, NOT yet built or booted

This source tree was written without network access, a Debian host, or a display. **No `.img` has been produced and
nothing here has been run on a real boot.** What *was* checked: shell scripts pass `sh -n`/`bash -n`, JS passes
`node --check`, JSON configs parse, and the shell daemon was run locally and its routing, token/host/origin guards and
input validation were exercised with curl. Everything else (package names, boot, Wayland, Chromium flags, Wi-Fi,
audio, video) is unverified until you run `build.sh` and `VERIFICATION.md`. Expect a few fixes on the first build.

## Architecture (and honest deviations from a from-scratch build)

| Layer | Choice |
|---|---|
| Base | Debian 13 "trixie" minimal rootfs (`mmdebstrap`), systemd, stock Debian kernel (custom kernel optional) |
| Boot | GRUB, GPT, BIOS + UEFI (removable path). **No Secure Boot** (unsigned GRUB). tty1 autologin -> sway |
| Compositor | sway (Wayland, wlroots, DRM/KMS), Mesa. Single full-screen browser, floating panel windows |
| Browser | Debian `chromium` package, not compiled here. Native tabs, bookmarks, history, downloads, touch UI (`--top-chrome-touch-ui`) |
| Shell UI | `browseos-shelld` (Python, 127.0.0.1:8787) serves HTML/CSS/JS panels: home page, quick settings, app launcher, settings (Wi-Fi manager, sound output, brightness, theme, Bluetooth, power) |
| Status bar | waybar: clock, network, volume, battery (only when present), launcher/keyboard/quick-settings buttons |
| Virtual keyboard | wvkbd, toggled from the status bar |
| Network | NetworkManager (DHCP, IPv4/IPv6, Ethernet, Wi-Fi, auto-reconnect), DNS via NetworkManager |
| Audio | PipeWire + WirePlumber (+Bluetooth A2DP via bluez) |
| Video | Chromium VA-API decode flags; hardware decode depends on GPU/driver |

Design honesty: the panels are web pages in Chromium app windows, so the "Android-like" look is HTML/CSS, not a native
toolkit. The browser chrome itself is Chromium's. Chromium is Debian's binary, because building Chromium needs 100+ GB
and hours.

## Build

    sudo apt install mmdebstrap parted rsync dosfstools e2fsprogs grub-pc-bin grub-efi-amd64-bin qemu-system-x86 ovmf
    sudo ./build.sh                       # -> out/browseos.img  (8 GB, grows to the disk on first boot)
    sudo DEBUG_ROOT_PW=changeme ./build.sh   # dev build: root login on Ctrl+Alt+F2 (root is locked otherwise)
    sudo SMOKE=1 ./build.sh               # serial-console smoke-test image
    ./scripts/qemu-run.sh out/browseos.img            # boot in QEMU with GL
    ./scripts/qemu-run.sh out/browseos-smoke.img smoke   # headless pass/fail boot test

Write to USB: `sudo dd if=out/browseos.img of=/dev/sdX bs=4M status=progress conv=fsync` (check `sdX` twice).
Custom kernel (optional): `./kernel/build-kernel.sh <6.12.y>` then `sudo KERNEL_DEBS=$PWD/out/kernel ./build.sh`.

## Hardware

x86-64 PCs, laptops and tablets, UEFI or legacy BIOS, 4 GB RAM recommended (2 GB tight). Intel/AMD GPUs are the
best-supported path for acceleration; NVIDIA runs through nouveau (software-like video). VMs: use virtio-gpu GL.
Not supported: ARM / Raspberry Pi (needs a different image), Secure Boot.

## Known limitations

- **No Widevine DRM** in Debian's Chromium: YouTube and open streams work; Netflix, Disney+, Prime Video do not.
- 60 FPS depends on the GPU. There is no frame-rate guarantee; CSS animations use compositor-friendly properties only.
- Time zone is UTC (change with `ln -sf /usr/share/zoneinfo/<Zone> /etc/localtime` in a dev build).
- Wayland virtual keyboard does not auto-pop on text focus; use the Keyboard button (or Super+K).
- Wi-Fi passwords are passed to `nmcli` as an argument, visible in `ps` to local processes. Single-user device, but worth knowing.
- Dark/light theme: written to a Chromium policy and GTK settings; whether Chromium applies it live is unverified.
- Panels run in a separate Chromium profile, costing extra RAM while open.
- Unverified details to check first: package names (`wvkbd`, `intel-media-va-driver-non-free`), `BrowserColorScheme`
  policy value format (see `chrome://policy`), sway `app_id` for the panels (`browseos-panel`, set via `--class`).

## Layout

    build.sh  packages.list  scripts/{customize,qemu-run}.sh   image build and test
    overlay/                  files copied into the rootfs (sway, waybar, Chromium policy/flags, systemd, polkit, sudoers)
    shell/bin/browseos-shelld control daemon and web server
    shell/web/                UI (index.html, static/app.{css,js}, diag page)
    kernel/                   optional custom kernel fragment and build script
    VERIFICATION.md           what to test, and how, before claiming a feature works
