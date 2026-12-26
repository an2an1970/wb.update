#!/bin/bash
set -Eeuo pipefail
exec >>/var/log/wb-firstboot.log 2>&1
echo "WB firstboot started: $(date -Is)"
BOOT=/boot/firmware
CMD="$BOOT/cmdline.txt"
PKG="$BOOT/wb-install/package.wbpkg"
UART="$BOOT/wb-install/setup-qr-uart.sh"
# The generated kernel-command-line.target does not pull in normal OS services.
# Start the non-graphical OS target so userconf, networking and SSH can run.
systemctl start multi-user.target
systemctl start NetworkManager.service
nm-online -q -t 120
# Restore SSH access before any other installation step, even if the package is missing.
KEYS="$BOOT/wb-install/authorized_keys"
if [[ -s "$KEYS" ]]; then
  id wb >/dev/null 2>&1 || { echo "wb user missing"; exit 1; }
  install -d -m 0700 -o wb -g wb /home/wb/.ssh
  AUTH_KEYS=/home/wb/.ssh/authorized_keys
  [[ ! -L "$AUTH_KEYS" ]] || { echo "ERROR: refusing SSH authorized_keys symlink"; exit 1; }
  touch "$AUTH_KEYS"
  chown wb:wb "$AUTH_KEYS"
  chmod 0600 "$AUTH_KEYS"
  while IFS= read -r key; do
    [[ -n "$key" ]] || continue
    grep -qxF -- "$key" "$AUTH_KEYS" || printf '%s\n' "$key" >> "$AUTH_KEYS"
  done < "$KEYS"
  chown wb:wb "$AUTH_KEYS"
  chmod 0600 "$AUTH_KEYS"
  systemctl enable --now ssh.service
  echo "WB SSH authorized_keys installed"
else
  echo "ERROR: WB SSH public keys missing: $KEYS"
  exit 1
fi
[[ -f "$PKG" && -f "$UART" ]] || { echo "Missing WB package or UART setup"; exit 1; }
# Configure appliance locale and keyboard without interactive Raspberry Pi wizard.
# Keep the hostname and host mappings selected by the OS/operator unchanged.
# Missing timezone data must not abort WB installation.
if [[ ! -e /usr/share/zoneinfo/Asia/Jerusalem ]]; then
  DEBIAN_FRONTEND=noninteractive apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y tzdata
fi
timedatectl set-timezone Asia/Jerusalem
if [[ -f /etc/default/keyboard ]]; then
  sed -i -E 's/^XKBLAYOUT=.*/XKBLAYOUT="us"/; s/^XKBVARIANT=.*/XKBVARIANT=""/' /etc/default/keyboard
fi
# Locale is optional for WB. Do not let malformed locale.gen or missing
# locale data prevent installation; keep the OS-provided working locale.
if locale -a 2>/dev/null | grep -qi '^en_US[.]utf8$'; then
  update-locale LANG=en_US.UTF-8 || echo "WARNING: locale update failed; continuing"
else
  echo "INFO: en_US.UTF-8 not installed; keeping current locale"
fi
python3 "$PKG" verify
python3 "$PKG" install --allow-unsigned --defer-reboot
# The installer leaves reboot control to this script so UART and cmdline
# cleanup complete before the immediate restart.
bash "$UART"
python3 - "$CMD" <<'PY'
from pathlib import Path
import re
import sys
p=Path(sys.argv[1])
s=p.read_text()
# Remove the complete quoted runner argument, including its script path.
s=re.sub(r'(?:^|\s)systemd\.run=(?:"[^"]*"|\S+)', "", s)
s=re.sub(r"(?:^|\s)systemd\.run_(?:success|failure)_action=\S+", "", s)
s=re.sub(r"(?:^|\s)systemd\.unit=kernel-command-line\.target(?=\s|$)", "", s)
p.write_text(s.strip()+"\n")
PY
echo "WB firstboot complete: $(date -Is)"
sync
systemctl reboot --no-block
