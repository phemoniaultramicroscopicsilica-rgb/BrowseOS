# Verification checklist

Mark each line only after you have seen it work. Results below are **not yet run**.

## 1. Build and boot

| Test | How | Result |
|---|---|---|
| Image builds | `sudo ./build.sh` finishes without error | not run |
| Boots in QEMU (BIOS and UEFI) | `./scripts/qemu-run.sh`; for BIOS drop the `-bios`/pflash option | not run |
| Smoke test | `sudo SMOKE=1 ./build.sh && ./scripts/qemu-run.sh out/browseos-smoke.img smoke` prints `SMOKE TEST: PASS` | not run |
| Boots on real hardware | USB stick, UEFI and legacy | not run |
| Boot time | `systemd-analyze` on a dev build (login on tty2) | not run |

## 2. Shell
- Status bar shows clock, network, volume; battery appears only on laptops.
- Apps / Quick settings / Keyboard buttons open the panel, the on-screen keyboard and toggle again on a second tap.
- Quick settings: Wi-Fi tile, Bluetooth, theme, volume, brightness all change the real setting.
- Settings -> Wi-Fi: scan, connect (WPA2 password), disconnect, forget; unplug Ethernet and confirm reconnect.
- Settings -> Sound: switch output device; Bluetooth speaker pairs with `bluetoothctl` (no pairing UI yet).
- Downloads: download a file; it lands in `~/Downloads`; `chrome://downloads` lists it.
- Theme: toggle dark/light; check `chrome://policy` shows `BrowserColorScheme` without errors.

## 3. Browser, video, audio
Open `http://127.0.0.1:8787/diag` (Apps -> Diagnostics). It reports codec support, WebGL/WebGL2 renderer (a name with
SwiftShader/llvmpipe means software), WebAssembly, WebRTC, IndexedDB, and whether decoding is power-efficient.

On a dev build also run: `vainfo` (VA-API profiles), then play a 1080p60 H.264 and a VP9 YouTube video and compare
`chrome://media-internals` (hardware decoder name) with `top` CPU use. Play local MP3, AAC, Opus, FLAC and WAV files.
Check `chrome://gpu` for "Video Decode: Hardware accelerated".

## 4. Hardware matrix (fill in)
| Machine | GPU | Wi-Fi | Touch | HW video | 60 FPS UI | Notes |
|---|---|---|---|---|---|---|
