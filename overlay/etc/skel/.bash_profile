# BrowseOS: tty1 goes straight into the graphical session. tty2..6 stay as plain logins.
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ "$(tty)" = "/dev/tty1" ]; then
    exec /usr/local/bin/browseos-session
fi
