#!/usr/bin/env bash
# Start GNOME over TigerVNC inside a Codespace (no systemd) and publish it
# through the Azure frp relay. Run as root; postStartCommand does this.
set -Eeuo pipefail

U="${DESKTOP_USER:-vscode}"
GEOMETRY="${DESKTOP_GEOMETRY:-1920x1080}"
DISPLAY_NUM=1
VNC_PORT=$((5900 + DISPLAY_NUM))
REMOTE_PORT=15901
LOG=/tmp/start-desktop.log

UID_N="$(id -u "$U")"
HOME_D="$(getent passwd "$U" | cut -d: -f6)"

VNC_PASSWORD="${VNC_PASSWORD:-}"
if (( ${#VNC_PASSWORD} < 12 )); then
  echo "VNC_PASSWORD Codespaces secret missing or shorter than 12 characters." >&2
  echo "Add it at https://github.com/settings/codespaces, then restart the codespace." >&2
  exit 1
fi

# The VNC login is the Linux account (TLS + PAM), so the full
# password is used. Classic VncAuth would keep only the first 8 characters.
echo "${U}:${VNC_PASSWORD}" | chpasswd

# --- Container fixes (no systemd/logind) ---
mkdir -p /run/dbus
if ! pgrep -x dbus-daemon -u messagebus >/dev/null; then
  rm -f /run/dbus/pid /run/dbus/system_bus_socket
  dbus-daemon --system --fork
fi
# GNOME Shell treats /run/systemd/seats as "logind is running"; it is not.
rm -rf /run/systemd/seats
install -d -m 700 -o "$U" -g "$U" "/run/user/${UID_N}"

# --- VNC session ---
install -d -m 700 -o "$U" -g "$U" "$HOME_D/.vnc"
cat > "$HOME_D/.vnc/xstartup" <<'XS'
#!/bin/sh
unset SESSION_MANAGER DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CONFIG_DIRS=/etc/xdg/xdg-ubuntu:/etc/xdg
export XDG_DATA_DIRS=/usr/share/ubuntu:/usr/local/share:/usr/share
export XDG_SESSION_TYPE=x11
export XDG_CURRENT_DESKTOP=ubuntu:GNOME
export XDG_SESSION_DESKTOP=ubuntu
export DESKTOP_SESSION=ubuntu
export GNOME_SHELL_SESSION_MODE=ubuntu
vncconfig -nowin &
exec dbus-launch --exit-with-session gnome-session --session=vnc
XS
chown "$U:$U" "$HOME_D/.vnc/xstartup"; chmod 755 "$HOME_D/.vnc/xstartup"

# Clean env: Codespaces exports variables (XDG_*, DBUS_*) that break GNOME.
CLEAN_ENV=(env -i "HOME=$HOME_D" "USER=$U" "LOGNAME=$U" SHELL=/bin/bash
  PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin LANG=C.UTF-8)

runuser -u "$U" -- "${CLEAN_ENV[@]}" tigervncserver -kill ":${DISPLAY_NUM}" >/dev/null 2>&1 || true
pkill -u "$U" -x gnome-session-binary 2>/dev/null || true
rm -f "/tmp/.X${DISPLAY_NUM}-lock" "/tmp/.X11-unix/X${DISPLAY_NUM}"

# -localhost yes: only frpc (and Codespaces port forwarding) can reach it.
runuser -u "$U" -- "${CLEAN_ENV[@]}" tigervncserver ":${DISPLAY_NUM}" \
  -localhost yes -geometry "$GEOMETRY" -depth 24 \
  -SecurityTypes TLSPlain -PlainUsers "$U" -PAMService tigervnc \
  -xstartup "$HOME_D/.vnc/xstartup" >"$LOG" 2>&1 < /dev/null

for _ in $(seq 1 30); do
  pgrep -u "$U" -x gnome-shell >/dev/null && break
  sleep 2
done
if pgrep -u "$U" -x gnome-shell >/dev/null; then
  echo "GNOME Shell is running."
else
  echo "WARNING: GNOME Shell did not start. Log:" >&2
  tail -n 40 "$HOME_D"/.vnc/*.log >&2 || true
fi

# --- Azure relay (frp) ---
RELAY=""
if [[ -n "${FRP_SERVER:-}" && -n "${FRP_TOKEN:-}" ]]; then
  install -d -m 755 /etc/frp
  umask 077
  cat > /etc/frp/frpc.toml <<TOML
serverAddr = "${FRP_SERVER}"
serverPort = 47391
loginFailExit = false
auth.method = "token"
auth.token = "${FRP_TOKEN}"
transport.tls.enable = true
log.to = "/var/log/frpc.log"

[[proxies]]
name = "vnc-gnome-codespace"
type = "tcp"
localIP = "127.0.0.1"
localPort = ${VNC_PORT}
remotePort = ${REMOTE_PORT}
TOML
  umask 022
  frpc verify -c /etc/frp/frpc.toml >/dev/null
  pkill -x frpc 2>/dev/null || true
  : > /var/log/frpc.log
  setsid nohup frpc -c /etc/frp/frpc.toml >/dev/null 2>&1 < /dev/null &
  for _ in $(seq 1 20); do
    grep -q 'start proxy success' /var/log/frpc.log 2>/dev/null && break
    sleep 1
  done
  if grep -q 'start proxy success' /var/log/frpc.log; then
    RELAY="${FRP_SERVER}:${REMOTE_PORT}"
  else
    echo "WARNING: relay not connected. Log:" >&2
    tail -n 20 /var/log/frpc.log >&2 || true
  fi
else
  echo "FRP_SERVER / FRP_TOKEN not set: relay skipped."
fi

echo "============================================"
echo " GNOME DESKTOP READY"
[[ -n "$RELAY" ]] && echo " Relay : vncviewer ${RELAY}"
echo " Local : gh codespace ports forward ${VNC_PORT}:${VNC_PORT}"
echo "         then vncviewer localhost:${VNC_PORT}"
echo " Login : user ${U}, password = VNC_PASSWORD"
echo "============================================"
