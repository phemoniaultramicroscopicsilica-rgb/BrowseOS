#!/bin/sh
# mmdebstrap customize hook. $1 = root of the new system. Runs on the build host, as root.
set -eu
ROOT="$1"
SRC="${BROWSEOS_SRC:?BROWSEOS_SRC not set}"

rsync -a "$SRC/overlay/" "$ROOT/"
install -d "$ROOT/usr/share/browseos/web/static"
install -m 0644 "$SRC"/shell/web/index.html "$SRC"/shell/web/diag.html "$ROOT/usr/share/browseos/web/"
install -m 0644 "$SRC"/shell/web/static/* "$ROOT/usr/share/browseos/web/static/"
install -m 0755 "$SRC/shell/bin/browseos-shelld" "$ROOT/usr/local/bin/browseos-shelld"
chmod 0440 "$ROOT/etc/sudoers.d/browseos"

if [ -n "${KERNEL_DEBS:-}" ]; then
    mkdir -p "$ROOT/tmp/kdebs"; cp "$KERNEL_DEBS"/*.deb "$ROOT/tmp/kdebs/"
    chroot "$ROOT" sh -c 'dpkg -i /tmp/kdebs/*.deb' ; rm -rf "$ROOT/tmp/kdebs"
fi

chroot "$ROOT" /bin/sh -e <<'CHROOT'
useradd -m -s /bin/bash browseos
for g in audio video input render netdev plugdev bluetooth; do
    getent group "$g" >/dev/null && usermod -aG "$g" browseos || true
done
passwd -l browseos
echo browseos > /etc/hostname
printf '127.0.0.1 localhost\n127.0.1.1 browseos\n' > /etc/hosts
ln -sf /usr/share/zoneinfo/UTC /etc/localtime
echo 'LANG=C.UTF-8' > /etc/default/locale
systemctl enable NetworkManager bluetooth systemd-timesyncd browseos-growroot.service browseos-smoke.service
systemctl mask NetworkManager-wait-online.service apt-daily.timer apt-daily-upgrade.timer e2scrub_all.timer
systemctl --global enable pipewire.socket pipewire-pulse.socket wireplumber.service || true
systemctl set-default multi-user.target
update-initramfs -u -k all
CHROOT

if [ -n "${DEBUG_ROOT_PW:-}" ]; then
    echo "root:$DEBUG_ROOT_PW" | chroot "$ROOT" chpasswd
    echo "NOTE: root password set from DEBUG_ROOT_PW (Ctrl+Alt+F2 for a login console)" >&2
fi
apt-get --root="$ROOT" clean 2>/dev/null || chroot "$ROOT" apt-get clean
