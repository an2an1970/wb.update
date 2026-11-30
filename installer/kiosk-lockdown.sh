#!/usr/bin/env bash
# X11/Openbox kiosk keyboard lockdown. Run as root on the device.
set -euo pipefail
[[ ${EUID} -eq 0 ]] || { echo "Run as root" >&2; exit 1; }
USER_NAME="${APP_USER:-wbui}"
HOME_DIR="$(getent passwd "$USER_NAME" | cut -d: -f6)"
[[ -n "$HOME_DIR" && -d "$HOME_DIR" ]] || { echo "Missing kiosk user" >&2; exit 1; }
BACKUP="/var/lib/wb-kiosk-lockdown"
OPENBOX_DIR="$HOME_DIR/.config/openbox"
OPENBOX_FILES=("$OPENBOX_DIR/lxde-pi-rc.xml" "$OPENBOX_DIR/rc.xml")
XORG_FILE="/etc/X11/xorg.conf.d/98-wb-keyboard-lockdown.conf"
LIGHTDM_FILE="/etc/lightdm/lightdm.conf.d/90-wb-kiosk-lockdown.conf"
mkdir -p "$BACKUP" "$OPENBOX_DIR" "$(dirname "$XORG_FILE")" "$(dirname "$LIGHTDM_FILE")"
# Configure the dedicated kiosk account for native Wayland. No desktop autostart.
if [[ "${1:-}" != "--disable" ]]; then
  dpkg --compare-versions "$(dpkg-query -W -f='${Version}' labwc)" ge 0.8.4
  test -f /usr/share/wayland-sessions/labwc.desktop
  uid="$(id -u "$USER_NAME")"
  group="$(id -gn "$USER_NAME")"
  install -d -o "$USER_NAME" -g "$group" "$HOME_DIR/.config" "$HOME_DIR/.config/labwc"
  install -d -m 0700 "$BACKUP/wayland"
  for path in "$HOME_DIR/.config/labwc/rc.xml" "$HOME_DIR/.config/labwc/autostart" /etc/lightdm/lightdm.conf /etc/lightdm/lightdm.conf.d/12-wb-autologin.conf; do
    name="$(echo "$path" | tr / _)"
    if [[ -f "$path" && ! -e "$BACKUP/wayland/$name" ]]; then
      cp -a "$path" "$BACKUP/wayland/$name"
    fi
  done
  cat > "$HOME_DIR/.config/labwc/rc.xml" <<'EOF'
<?xml version="1.0"?>
<labwc_config>
  <touch deviceName="11-005d Goodix Capacitive TouchScreen" mapToOutput="DSI-2" mouseEmulation="no"/>
  <keyboard>
EOF
  for key in A-Tab A-S-Tab A-F4 A-space C-A-Delete C-A-BackSpace C-l C-t C-w C-n C-S-n C-S-t C-S-i C-S-j C-S-Delete C-r C-F4 C-Page_Up C-Page_Down F11 F12 Super_L Super_R; do
    printf '    <keybind key="%s"><action name="Execute" command="/usr/bin/true"/></keybind>\n' "$key"
  done >> "$HOME_DIR/.config/labwc/rc.xml"
  printf '  </keyboard>\n</labwc_config>\n' >> "$HOME_DIR/.config/labwc/rc.xml"
  : > "$HOME_DIR/.config/labwc/autostart"
  chown "$USER_NAME:$group" "$HOME_DIR/.config/labwc/"{rc.xml,autostart}
  chmod 644 "$HOME_DIR/.config/labwc/rc.xml"
  chmod 755 "$HOME_DIR/.config/labwc/autostart"
  install -d /etc/lightdm/lightdm.conf.d /etc/systemd/system/wb-ui.service.d
  cat > /etc/lightdm/lightdm.conf.d/12-wb-autologin.conf <<EOF
[Seat:*]
autologin-user=$USER_NAME
autologin-user-timeout=0
user-session=labwc
autologin-session=labwc
EOF
  if [[ -f /etc/lightdm/lightdm.conf ]]; then
    sed -i -E "s/^(user-session|autologin-session)[[:space:]]*=.*/\\1=labwc/; s/^autologin-user[[:space:]]*=.*/autologin-user=$USER_NAME/" /etc/lightdm/lightdm.conf
  fi
  cat > /etc/systemd/system/wb-ui.service.d/99-wayland-test.conf <<EOF
[Service]
Environment=DISPLAY=
Environment=XAUTHORITY=
Environment=XDG_RUNTIME_DIR=/run/user/$uid
Environment=WAYLAND_DISPLAY=wayland-0
Environment=XDG_SESSION_TYPE=wayland
ExecStartPre=
ExecStartPre=/bin/sh -c 'until test -S "\$XDG_RUNTIME_DIR/\$WAYLAND_DISPLAY"; do sleep 1; done'
ExecStartPre=/bin/sh -c 'until /usr/bin/curl -fsS http://127.0.0.1:7777/favicon.ico >/dev/null; do sleep 1; done'
ExecStart=
ExecStart=/usr/lib/chromium/chromium --ozone-platform=wayland --kiosk --remote-debugging-address=127.0.0.1 --remote-debugging-port=9222 --user-data-dir=$HOME_DIR/.config/wb-screen-chromium --disable-gpu --noerrdialogs --disable-session-crashed-bubble --disable-infobars --check-for-update-interval=31536000 --disable-screensaver --disable-pinch --overscroll-history-navigation=0 http://127.0.0.1:7777/
EOF
  # X11 shortcut grabs do not protect a native Wayland client.
  systemctl disable --now wb-kiosk-keyboard.service 2>/dev/null || true
  systemctl mask ctrl-alt-del.target
  systemctl daemon-reload
  echo "Wayland kiosk configured; reboot required."
  exit 0
fi
if [[ "${1:-}" == "--disable" ]]; then
  for item in "${OPENBOX_FILES[@]}" "$XORG_FILE" "$LIGHTDM_FILE"; do
    name="$(echo "$item" | tr / _)"
    if [[ -f "$BACKUP/$name" ]]; then
      cp -p "$BACKUP/$name" "$item"
    elif [[ "$item" == "$OPENBOX_DIR/"* ]]; then
      if [[ -f "$BACKUP/$name.created" || ( "$item" == "$OPENBOX_DIR/lxde-pi-rc.xml" && -f "$BACKUP/openbox-created" ) ]]; then rm -f "$item"; fi
    else
      rm -f "$item"
    fi
  done
  rm -f "$BACKUP/openbox-created"
  for item in "${OPENBOX_FILES[@]}"; do
    name="$(echo "$item" | tr / _)"
    rm -f "$BACKUP/$name.created"
  done
  if [[ -f "$HOME_DIR/.config/labwc/rc.xml" ]]; then
    python3 - "$HOME_DIR/.config/labwc/rc.xml" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
p.write_text(re.sub(r'<keyboard>.*?</keyboard>', '<keyboard><default/></keyboard>', p.read_text(), flags=re.S))
PY
  fi
  systemctl unmask ctrl-alt-del.target 2>/dev/null || true
  systemctl disable --now wb-kiosk-keyboard.service 2>/dev/null || true
  rm -f /etc/systemd/system/wb-kiosk-keyboard.service
  systemctl daemon-reload
  echo "Lockdown disabled; reboot to restore Xorg and LightDM behavior."
  exit 0
fi
for item in "${OPENBOX_FILES[@]}" "$XORG_FILE" "$LIGHTDM_FILE"; do
  name="$(echo "$item" | tr / _)"
  if [[ -f "$item" && ! -e "$BACKUP/$name" && ! -e "$BACKUP/$name.created" ]]; then
    if [[ "$item" != "$OPENBOX_DIR/lxde-pi-rc.xml" || ! -f "$BACKUP/openbox-created" ]]; then
      cp -p "$item" "$BACKUP/$name"
    fi
  fi
done
# Preserve window rules, themes and menus in both supported Openbox sessions.
for OPENBOX_FILE in "${OPENBOX_FILES[@]}"; do
OPENBOX_TEMPLATE="/etc/xdg/openbox/$(basename "$OPENBOX_FILE")"
name="$(echo "$OPENBOX_FILE" | tr / _)"
CREATED_MARKER="$BACKUP/$name.created"
if [[ ! -f "$OPENBOX_FILE" ]]; then
  if [[ ! -f "$OPENBOX_TEMPLATE" || -L "$OPENBOX_TEMPLATE" ]]; then
    echo "Openbox system template missing or unsafe: $OPENBOX_TEMPLATE" >&2
    exit 1
  fi
  cp -p "$OPENBOX_TEMPLATE" "$OPENBOX_FILE"
  touch "$CREATED_MARKER"
fi
if [[ -f "$OPENBOX_FILE" ]]; then
  python3 - "$OPENBOX_FILE" <<'PY'
import pathlib, re, sys
p=pathlib.Path(sys.argv[1])
s=p.read_text()
s,n=re.subn(r'<keyboard(?:\s[^>]*)?>.*?</keyboard>', '<keyboard/>', s, count=1, flags=re.S)
if n!=1 and not re.search(r'<keyboard\s*/>', s): raise SystemExit('Openbox keyboard section not found; refusing to overwrite config')
p.write_text(s)
PY
else
  echo "Openbox config missing: $OPENBOX_FILE" >&2
  exit 1
fi
chown "$USER_NAME:$(id -gn "$USER_NAME")" "$OPENBOX_FILE"
done
cat > "$XORG_FILE" <<'EOF'
Section "ServerFlags"
    Option "DontVTSwitch" "true"
    Option "DontZap" "true"
EndSection
EOF
cat > "$LIGHTDM_FILE" <<'EOF'
[Seat:*]
xserver-command=X -nolisten tcp -novtswitch
EOF
# Prevent systemd-logind from interpreting Ctrl+Alt+Del at the console.
systemctl mask ctrl-alt-del.target
# X11 grabs browser and desktop shortcuts before Chromium receives them.
cat > /usr/local/bin/wb-kiosk-keyboard <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
export DISPLAY=:0
export XAUTHORITY=/home/${APP_USER:-wbui}/.Xauthority
command -v xbindkeys >/dev/null || { echo "xbindkeys not installed" >&2; exit 1; }
exec xbindkeys -n -f /etc/wb-kiosk-xbindkeysrc
EOF
chmod 755 /usr/local/bin/wb-kiosk-keyboard
# xbindkeys consumes shortcuts using a no-op command. Never grab plain typing keys.
{
  echo '# Managed by WB kiosk lockdown. Empty command consumes the key.'
  for key in 'Alt + Tab' 'Alt + Shift + Tab' 'Alt + F4' 'Alt + space' 'Control + Alt + Delete' 'Control + Alt + BackSpace' 'Control + l' 'Control + t' 'Control + w' 'Control + n' 'Control + Shift + n' 'Control + Shift + t' 'Control + Shift + i' 'Control + Shift + j' 'Control + Shift + Delete' 'Control + r' 'Control + F4' 'Control + Page_Up' 'Control + Page_Down' 'F11' 'F12' 'Super_L' 'Super_R'; do
    printf '"true"\n  %s\n\n' "$key"
  done
} > /etc/wb-kiosk-xbindkeysrc
cat > /etc/systemd/system/wb-kiosk-keyboard.service <<EOF
[Unit]
Description=WB kiosk X11 shortcut blocker
After=display-manager.service
Wants=display-manager.service
[Service]
Type=simple
User=$USER_NAME
Environment=DISPLAY=:0
Environment=XAUTHORITY=$HOME_DIR/.Xauthority
ExecStart=/usr/bin/xbindkeys -n -f /etc/wb-kiosk-xbindkeysrc
Restart=always
RestartSec=3
[Install]
WantedBy=graphical.target
EOF
if ! command -v xbindkeys >/dev/null; then
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y xbindkeys
fi
systemctl daemon-reload
systemctl enable --now wb-kiosk-keyboard.service
echo "Configured. Reboot to apply Xorg/LightDM changes."
echo "Rollback: sudo bash $0 --disable; sudo systemctl unmask ctrl-alt-del.target; sudo reboot"
