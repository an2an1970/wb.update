import unittest
from unittest.mock import patch
from pathlib import Path
from installer import bootstrap

class BootstrapTests(unittest.TestCase):
    def test_unit_files_run_as_wbui(self):
        self.assertIn("User=wbui", bootstrap.SERVER_UNIT)
        self.assertIn("User=wbui", bootstrap.UI_UNIT)
        self.assertIn("ExecStart=/usr/bin/java -jar /opt/wb.srv/wb.srv.jar", bootstrap.SERVER_UNIT)

    def test_boot_reset_pins_match_pi_hardware(self):
        self.assertIn("pinctrl set 18 op pn dl", bootstrap.BOOT)
        self.assertIn("pinctrl set 17 op pn dl", bootstrap.RESET)

    def test_does_not_overwrite_conflicting_service(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "service"
            path.write_text("custom")
            with self.assertRaises(RuntimeError):
                bootstrap.write_if_absent(path, "new")

if __name__ == "__main__":
    unittest.main()

class WaylandKioskTests(unittest.TestCase):
    def test_wayland_configuration_is_bundled(self):
        from pathlib import Path
        script = Path(bootstrap.__file__).with_name("kiosk-lockdown.sh").read_text()
        for expected in ('mouseEmulation="no"', '--ozone-platform=wayland',
                         'user-session=labwc', 'A-F4', 'C-S-i',
                         'wayland-0', 'wb-kiosk-keyboard.service'):
            self.assertIn(expected, script)

class WifiRadioTests(unittest.TestCase):
    def test_radio_enable(self):
        from unittest.mock import patch, call
        from installer import network_support
        with patch.object(network_support.shutil, "which", return_value="/usr/sbin/rfkill"), \
             patch.object(network_support.subprocess, "run") as run, \
             patch.object(network_support.subprocess, "check_output", return_value="enabled\n"):
            network_support.enable_wifi_radio()
            self.assertEqual(run.call_args_list, [
                call(["rfkill", "unblock", "wifi"], check=True),
                call(["nmcli", "radio", "wifi", "on"], check=True)])


class SharedDependencyTests(unittest.TestCase):
    def test_required_packages_are_targeted(self):
        for package in ("labwc", "chromium-browser", "openjdk-17-jre-headless",
                        "network-manager", "rfkill", "python3-dbus",
                        "python3-serial", "device-tree-compiler", "rsync"):
            self.assertIn(package, bootstrap.WB_PACKAGES)

    def test_groups_append_only_missing_memberships(self):
        from types import SimpleNamespace
        groups = {name: SimpleNamespace(gr_gid=i+10, gr_mem=[])
                  for i, name in enumerate(bootstrap.WB_GROUPS)}
        groups["audio"].gr_mem = ["wbui"]
        account = SimpleNamespace(pw_name="wbui", pw_gid=100)
        with patch.object(bootstrap.pwd, "getpwnam", return_value=account), \
             patch.object(bootstrap.grp, "getgrnam", side_effect=groups.__getitem__), \
             patch.object(bootstrap.os, "getgrouplist", return_value=[100, *range(10,16)]), \
             patch.object(bootstrap, "command") as command:
            bootstrap.ensure_wb_groups()
            command.assert_called_once_with("usermod", "-aG",
                                            "video,input,render,dialout,gpio", "wbui")

    def test_update_provisions_before_dependency_checks_and_flash(self):
        source = (Path(bootstrap.__file__).parent / "install.py").read_text()
        start = source.index("    ensure_packages()")
        self.assertLess(start, source.index("    ensure_wb_groups()", start))
        self.assertLess(start, source.index("    check_dependencies()", start))
        self.assertLess(start, source.index('run("systemctl", "stop", "wb-srv.service")', start))


class PoweroffPolicyTests(unittest.TestCase):
    def test_policy_is_limited_to_appliance_poweroff_and_reboot(self):
        import re
        from installer import network_support
        self.assertIn('subject.user === "wbui"', network_support.POWER_RULE)
        self.assertEqual(set(re.findall(r'"(org\.[^"]+)"', network_support.POWER_RULE)), {
            "org.freedesktop.login1.power-off",
            "org.freedesktop.login1.power-off-multiple-sessions",
            "org.freedesktop.login1.reboot",
            "org.freedesktop.login1.reboot-multiple-sessions",
        })
        self.assertIn("polkit.Result.NOT_HANDLED", network_support.POWER_RULE)

    def test_policy_installed_in_shared_install_path(self):
        from installer import network_support
        from unittest.mock import call
        import inspect
        self.assertIn("install_file(POWER_POLKIT, POWER_RULE)",
                      inspect.getsource(network_support.install))
        self.assertEqual(network_support.POWER_POLKIT.name, "10-wb-poweroff.rules")


class BacklightPolicyTests(unittest.TestCase):
    def test_rule_targets_only_verified_panel(self):
        self.assertIn('SUBSYSTEM=="backlight"', bootstrap.BACKLIGHT_RULE)
        self.assertIn('KERNEL=="11-0045"', bootstrap.BACKLIGHT_RULE)
        self.assertIn('chgrp video /sys%p/brightness', bootstrap.BACKLIGHT_RULE)
        self.assertIn('chmod g+w /sys%p/brightness', bootstrap.BACKLIGHT_RULE)
        self.assertNotIn("0666", bootstrap.BACKLIGHT_RULE)

    def test_update_applies_backlight_policy(self):
        source = (Path(bootstrap.__file__).parent / "install.py").read_text()
        self.assertIn("    ensure_wb_groups()\n    ensure_backlight()", source)


class FfmpegDependencyTests(unittest.TestCase):
    def test_ffmpeg_is_installed_as_a_shared_appliance_dependency(self):
        self.assertIn("ffmpeg", bootstrap.WB_PACKAGES)

    def test_installer_verifies_libx264_encoder(self):
        import inspect
        source = inspect.getsource(bootstrap.ensure_packages)
        self.assertIn('["/usr/bin/ffmpeg", "-hide_banner", "-encoders"]', source)
        self.assertIn('"libx264" not in encoders.stdout', source)
        self.assertIn("lacks the required libx264 encoder", source)


class CleanInstallPreservationTests(unittest.TestCase):
    def test_first_install_does_not_force_hostname_or_rewrite_hosts(self):
        from inspect import getsource
        source = getsource(bootstrap.provision)
        self.assertNotIn("hostnamectl", source)
        self.assertNotIn("hosts = Path", source)

        firstboot = (Path(__file__).resolve().parents[1] / "bootstrap" / "wb-firstboot.sh").read_text()
        self.assertNotIn("hostnamectl set-hostname", firstboot)
        self.assertNotIn("127.0.1.1", firstboot)

    def test_firstboot_defers_installer_reboot_until_uart_and_cmdline_cleanup_finish(self):
        firstboot = (Path(__file__).resolve().parents[1] / "bootstrap" / "wb-firstboot.sh").read_text()
        install_at = firstboot.index("install --allow-unsigned --defer-reboot")
        uart_at = firstboot.index('bash "$UART"')
        cleanup_at = firstboot.index("p.write_text(s.strip()+")
        reboot_at = firstboot.index("systemctl reboot --no-block")
        self.assertLess(install_at, uart_at)
        self.assertLess(uart_at, cleanup_at)
        self.assertLess(cleanup_at, reboot_at)
        self.assertNotIn("shutdown -r +1", firstboot)
        self.assertNotIn("shutdown -c", firstboot)

    def test_firstboot_appends_ssh_keys_without_replacing_existing_keys(self):
        firstboot = (Path(__file__).resolve().parents[1] / "bootstrap" / "wb-firstboot.sh").read_text()
        self.assertIn('grep -qxF -- "$key" "$AUTH_KEYS"', firstboot)
        self.assertNotIn('install -m 0600 -o wb -g wb "$KEYS" /home/wb/.ssh/authorized_keys', firstboot)

    def test_sd_preparation_uses_local_device_specific_files(self):
        prepare = (Path(__file__).resolve().parents[1] / "bootstrap" / "prepare-wb-sd.sh").read_text()
        self.assertIn('DEVICE_FILES_DIR="${WB_DEVICE_FILES_DIR:-$SCRIPT_DIR}"', prepare)
        for remote in ("bootstrap/reference/settings.json", "bootstrap/reference/script.js",
                       "bootstrap/reference/application-local.properties"):
            self.assertNotIn(remote, prepare)
        self.assertIn('copy_checked "$DEVICE_FILES_DIR/$f"', prepare)
        self.assertIn('copy_checked "$DEVICE_FILES_DIR/application-local.properties"', prepare)

    def test_saved_network_and_vpn_configuration_is_not_rewritten(self):
        from installer import network_support
        source = Path(network_support.__file__).read_text()
        self.assertIn("never changes saved connections or hostname", source)
        self.assertNotIn("/etc/NetworkManager/system-connections", source)
        self.assertNotIn("/etc/wireguard", source)
