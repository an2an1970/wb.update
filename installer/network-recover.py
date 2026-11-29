#!/usr/bin/env python3
import argparse
import base64
import fcntl
import json
import os
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

TERMINAL = {"CONFIRMED", "ROLLED_BACK", "ROLLBACK_FAILED", "EXPIRED"}
ROLLBACKABLE = {"APPLYING", "AWAITING_CONFIRMATION", "ROLLING_BACK"}


def nm(*args):
    cmd = ["/usr/bin/nmcli", "--wait", "20", "--terse", "--escape", "yes", *args]
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)


def nm_capture(*args):
    cmd = ["/usr/bin/nmcli", "--wait", "20", "--terse", "--escape", "yes", *args]
    p = subprocess.run(cmd, check=True, capture_output=True, text=True, timeout=30)
    return p.stdout.rstrip("\n")


def active_uuids():
    p = subprocess.run(
        ["/usr/bin/nmcli", "--wait", "10", "--terse", "--escape", "yes",
         "--get-values", "UUID", "connection", "show", "--active"],
        check=True, capture_output=True, text=True, timeout=15,
    )
    return {line.strip() for line in p.stdout.splitlines() if line.strip()}


def atomic_write(path: Path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=path.name + ".", suffix=".tmp", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, indent=2, sort_keys=False)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_name, path)
        dir_fd = os.open(path.parent, os.O_RDONLY)
        try:
            os.fsync(dir_fd)
        finally:
            os.close(dir_fd)
    finally:
        try:
            os.unlink(tmp_name)
        except FileNotFoundError:
            pass


def connection_exists(uuid):
    p = subprocess.run(
        ["/usr/bin/nmcli", "--wait", "10", "--terse", "--escape", "yes",
         "--get-values", "connection.uuid", "connection", "show", "uuid", uuid],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15,
    )
    return p.returncode == 0


def profile_property(uuid, field):
    return nm_capture("--get-values", field, "connection", "show", "uuid", uuid)


def wifi_secret(uuid):
    import dbus
    bus = dbus.SystemBus()
    settings_obj = bus.get_object("org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager/Settings")
    settings = dbus.Interface(settings_obj, "org.freedesktop.NetworkManager.Settings")
    profile_path = settings.GetConnectionByUuid(uuid)
    profile_obj = bus.get_object("org.freedesktop.NetworkManager", profile_path)
    profile = dbus.Interface(profile_obj, "org.freedesktop.NetworkManager.Settings.Connection")
    secrets = profile.GetSecrets("802-11-wireless-security")
    security = secrets.get("802-11-wireless-security", {})
    value = security.get("psk")
    return None if value is None else str(value)


def restore_wifi_secret(path: Path, snapshot):
    if snapshot.get("created") or not snapshot.get("wifi") or not snapshot.get("keyMgmt"):
        return
    secret_path = path.with_suffix(".secret")
    if not secret_path.exists():
        return
    lines = secret_path.read_text(encoding="utf-8").splitlines()
    if len(lines) < 2 or lines[0] != snapshot["profileId"]:
        raise RuntimeError("invalid rollback secret")
    secret = base64.b64decode(lines[1]).decode("utf-8")
    import dbus
    bus = dbus.SystemBus()
    settings_obj = bus.get_object("org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager/Settings")
    settings = dbus.Interface(settings_obj, "org.freedesktop.NetworkManager.Settings")
    profile_path = settings.GetConnectionByUuid(snapshot["profileId"])
    profile_obj = bus.get_object("org.freedesktop.NetworkManager", profile_path)
    profile = dbus.Interface(profile_obj, "org.freedesktop.NetworkManager.Settings.Connection")
    values = profile.GetSettings()
    security = values.get("802-11-wireless-security", dbus.Dictionary({}, signature="sv"))
    security["key-mgmt"] = dbus.String("wpa-psk")
    security["psk"] = dbus.String(secret)
    security["psk-flags"] = dbus.UInt32(0)
    values["802-11-wireless-security"] = security
    profile.Update(values)


def restore_snapshot(snapshot):
    uuid = snapshot["profileId"]
    if snapshot.get("created"):
        if connection_exists(uuid):
            nm("connection", "delete", "uuid", uuid)
        return
    args = [
        "connection", "modify", "uuid", uuid,
        "connection.autoconnect", snapshot.get("autoconnect", ""),
        "ipv4.method", snapshot.get("ipv4Method", ""),
        "ipv4.addresses", snapshot.get("addresses", ""),
        "ipv4.gateway", snapshot.get("gateway", ""),
        "ipv4.route-metric", snapshot.get("routeMetric", ""),
        "ipv4.ignore-auto-dns", snapshot.get("ignoreAutoDns", ""),
        "ipv4.dns", snapshot.get("dns", ""),
    ]
    if snapshot.get("wifi"):
        args += [
            "802-11-wireless.ssid", snapshot.get("ssid", ""),
            "802-11-wireless.hidden", snapshot.get("hidden", ""),
            "802-11-wireless-security.key-mgmt", snapshot.get("keyMgmt", ""),
        ]
    nm(*args)
    active = uuid in active_uuids()
    if snapshot.get("active", False):
        nm("connection", "up", "uuid", uuid)
    elif active:
        nm("connection", "down", "uuid", uuid)


def verify_snapshot(path: Path, snapshot):
    uuid = snapshot["profileId"]
    if snapshot.get("created"):
        if connection_exists(uuid):
            raise RuntimeError("created profile still exists")
        return

    expected = {
        "connection.autoconnect": snapshot.get("autoconnect", ""),
        "ipv4.method": snapshot.get("ipv4Method", ""),
        "ipv4.addresses": snapshot.get("addresses", ""),
        "ipv4.gateway": snapshot.get("gateway", ""),
        "ipv4.route-metric": snapshot.get("routeMetric", ""),
        "ipv4.ignore-auto-dns": snapshot.get("ignoreAutoDns", ""),
        "ipv4.dns": snapshot.get("dns", ""),
    }
    if snapshot.get("wifi"):
        expected.update({
            "802-11-wireless.ssid": snapshot.get("ssid", ""),
            "802-11-wireless.hidden": snapshot.get("hidden", ""),
            "802-11-wireless-security.key-mgmt": snapshot.get("keyMgmt", ""),
        })
    for field, value in expected.items():
        if profile_property(uuid, field) != (value or ""):
            raise RuntimeError("profile property differs: " + field)
    if (uuid in active_uuids()) != bool(snapshot.get("active", False)):
        raise RuntimeError("profile active state differs")

    secret_path = path.with_suffix(".secret")
    if snapshot.get("wifi") and snapshot.get("keyMgmt") and secret_path.exists():
        lines = secret_path.read_text(encoding="utf-8").splitlines()
        if len(lines) < 2 or lines[0] != uuid:
            raise RuntimeError("invalid rollback secret")
        expected_secret = base64.b64decode(lines[1]).decode("utf-8")
        if wifi_secret(uuid) != expected_secret:
            raise RuntimeError("wifi secret differs")


def rollback_file(path: Path):
    lock_path = path.with_suffix(".lock")
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    with open(lock_path, "a+", encoding="utf-8") as lock:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        if not path.exists():
            return 0
        with path.open("r", encoding="utf-8") as fh:
            tx = json.load(fh)
        state = tx.get("state")
        if state in TERMINAL or state not in ROLLBACKABLE:
            return 0
        tx["state"] = "ROLLING_BACK"
        atomic_write(path, tx)
        try:
            for snapshot in (tx.get("snapshots") or {}).values():
                restore_snapshot(snapshot)
                restore_wifi_secret(path, snapshot)
            if tx.get("hostnameSnapshot"):
                subprocess.run(
                    ["/usr/bin/hostnamectl", "set-hostname", tx["hostnameSnapshot"]],
                    check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20,
                )
            for snapshot in (tx.get("snapshots") or {}).values():
                verify_snapshot(path, snapshot)
            if tx.get("hostnameSnapshot"):
                actual_hostname = Path("/etc/hostname").read_text(encoding="utf-8").strip()
                if actual_hostname != tx["hostnameSnapshot"]:
                    raise RuntimeError("hostname differs")
            tx["state"] = "ROLLED_BACK"
            tx["error"] = None
            atomic_write(path, tx)
            try:
                path.with_suffix(".secret").unlink()
            except FileNotFoundError:
                pass
            return 0
        except Exception:
            tx["state"] = "ROLLBACK_FAILED"
            tx["error"] = "ROLLBACK_FAILED"
            atomic_write(path, tx)
            return 2



def wait_and_rollback(path: Path):
    if not path.exists():
        return 0
    try:
        with path.open("r", encoding="utf-8") as fh:
            tx = json.load(fh)
        if tx.get("state") in TERMINAL or tx.get("state") not in ROLLBACKABLE:
            return 0
        deadline = tx.get("deadline")
        if not deadline:
            return 2
        deadline_dt = datetime.fromisoformat(deadline.replace("Z", "+00:00"))
        delay = (deadline_dt - datetime.now(timezone.utc)).total_seconds()
        if delay > 0:
            time.sleep(delay)
        return rollback_file(path)
    except Exception:
        return 2


def recover_all(directory: Path):
    result = 0
    if not directory.is_dir():
        return 0
    for path in sorted(directory.glob("*.json")):
        result = max(result, rollback_file(path))
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("transaction", nargs="?")
    parser.add_argument("--recover-all", dest="directory")
    parser.add_argument("--wait", action="store_true")
    args = parser.parse_args()
    if args.directory:
        return recover_all(Path(args.directory))
    if not args.transaction:
        parser.error("transaction file is required")
    path = Path(args.transaction)
    if args.wait:
        return wait_and_rollback(path)
    return rollback_file(path)


if __name__ == "__main__":
    sys.exit(main())
