#!/bin/bash
set -Eeuo pipefail
exec >>/var/log/wb-firstboot.log 2>&1
echo "WB firstboot started: $(date -Is)"
BOOT=/boot/firmware
CMD="$BOOT/cmdline.txt"
PKG="$BOOT/wb-install/package.wbpkg"
UART="$BOOT/wb-install/setup-qr-uart.sh"
# Restore SSH access before any other installation step, even if the package is missing.
KEYS="$BOOT/wb-install/authorized_keys"
if [[ -s "$KEYS" ]]; then
  id wb >/dev/null 2>&1 || { echo "wb user missing"; exit 1; }
  install -d -m 0700 -o wb -g wb /home/wb/.ssh
  install -m 0600 -o wb -g wb "$KEYS" /home/wb/.ssh/authorized_keys
  systemctl enable --now ssh.service
  echo "WB SSH authorized_keys installed"
else
  echo "ERROR: WB SSH public keys missing: $KEYS"
  exit 1
fi
[[ -f "$PKG" && -f "$UART" ]] || { echo "Missing WB package or UART setup"; exit 1; }
# Configure appliance locale and keyboard without interactive Raspberry Pi wizard.
hostnamectl set-hostname wb22
if grep -Eq '^127[.]0[.]1[.]1[[:space:]]' /etc/hosts; then
  sed -i -E 's/^127[.]0[.]1[.]1[[:space:]].*/127.0.1.1 wb22/' /etc/hosts
else
  printf '\n127.0.1.1 wb22\n' >> /etc/hosts
fi
# Missing timezone data must not abort WB installation.
if [[ ! -e /usr/share/zoneinfo/Asia/Jerusalem ]]; then
  DEBIAN_FRONTEND=noninteractive apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y tzdata
fi
timedatectl set-timezone Asia/Jerusalem
if [[ -f /etc/default/keyboard ]]; then
  sed -i -E 's/^XKBLAYOUT=.*/XKBLAYOUT="us"/; s/^XKBVARIANT=.*/XKBVARIANT=""/' /etc/default/keyboard
fi
# Use an installed locale; locale setup must not block appliance installation.
if [[ -f /etc/locale.gen ]]; then
  sed -i -E 's/^[[:space:]]*#[[:space:]]*(en_US[.]UTF-8[[:space:]]+UTF-8).*/\1/' /etc/locale.gen
  if ! grep -Eq '^en_US[.]UTF-8[[:space:]]+UTF-8' /etc/locale.gen; then
    printf '%s\n' 'en_US.UTF-8 UTF-8' >> /etc/locale.gen
  fi
  locale-gen
  if locale -a | grep -qi '^en_US[.]utf8$'; then
    update-locale LANG=en_US.UTF-8
  else
    echo "WARNING: en_US.UTF-8 unavailable; retaining system locale"
  fi
fi
python3 "$PKG" verify
python3 "$PKG" install --allow-unsigned
# The package stages its resume service and schedules a reboot.
# Cancel that delayed reboot while configuring the boot overlay.
shutdown -c || true
bash "$UART"
python3 - "$CMD" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
tokens=[t for t in s.split() if not (t.startswith("systemd.run=") or t.startswith("systemd.run_success_action=") or t.startswith("systemd.run_failure_action="))]
p.write_text(" ".join(tokens)+"\n")
PY
echo "WB firstboot complete: $(date -Is)"
shutdown -r +1 "WB bootstrap continuation"
